// Per-process diagnostics. Never log text input or write to scene assets.
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#ifdef _WIN32
#include <windows.h>
#include <dbghelp.h>
#include <wchar.h>
#include <string.h>
static HANDLE journal = INVALID_HANDLE_VALUE;
static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
static ULONGLONG epoch;
static LPTOP_LEVEL_EXCEPTION_FILTER previous_filter;
static volatile LONG faulting;
static wchar_t dump_path[MAX_PATH+96];
static uintptr_t image, limit;
static __typeof__(&MiniDumpWriteDump) dump;

static void append(const char *s, DWORD n)
{
    DWORD done;
    if (journal!=INVALID_HANDLE_VALUE) WriteFile(journal,s,n,&done,NULL);
}

// The first instruction can be at address zero. Preserve the interrupted
// context and stack, not a backtrace starting inside the handler.
static void value(const char *label, uint64_t x)
{
    char line[100];
    unsigned n=0;
    while (*label && n<72) line[n++]=*label++;
    line[n++]='='; line[n++]='0'; line[n++]='x';
    for (int i=15;i>=0;i--) line[n++]="0123456789abcdef"[(x>>(4*i))&15];
    line[n++]='\r'; line[n++]='\n';
    append(line,n);
}

#ifdef AK_DLM_SITES
extern const char *ak_editor_dlm_site(void);
static void write_site(const char *site)
{
    if (!site) return;
    char text[256]; SIZE_T n=0;
    if (!ReadProcessMemory(GetCurrentProcess(),site,text,sizeof(text)-1,&n) || !n) return;
    text[n]=0;
    append(text,(DWORD)strlen(text));
    append("\r\n",2);
}

void ak_editor_dlm_failure(const char *site,const char *reason)
{
    if (journal==INVALID_HANDLE_VALUE) return;
    append("DLM runtime error\r\n",19);
    write_site(site);
    write_site(reason);
    FlushFileBuffers(journal);
}
#endif

// A null indirect call returns to the intercepting module. Only record
// its basename and offset, never the user's installation path.
static void fault_module(uintptr_t pc, int caller)
{
    MEMORY_BASIC_INFORMATION region;
    if (!VirtualQuery((LPCVOID)pc,&region,sizeof(region)) || region.Type!=MEM_IMAGE) return;
    char path[MAX_PATH];
    DWORD n=GetModuleFileNameA((HMODULE)region.AllocationBase,path,MAX_PATH);
    if (n && n<MAX_PATH) {
        DWORD first=n;
        while (first && path[first-1]!='\\') --first;
        if (caller) append("Return module=",14);
        else append("Fault module=",13);
        append(path+first,n-first);
        append("\r\n",2);
    }
    value(caller ? "Return module RVA" : "Fault module RVA",pc-(uintptr_t)region.AllocationBase);
}

static LONG WINAPI last_fault(EXCEPTION_POINTERS *info)
{
    if (info && info->ExceptionRecord && InterlockedCompareExchange(&faulting,1,0)==0) {
        EXCEPTION_RECORD *e=info->ExceptionRecord;
        value("Unhandled code",e->ExceptionCode);
        value("ms",GetTickCount64()-epoch);
        value("tid",GetCurrentThreadId());
        value("address",(uintptr_t)e->ExceptionAddress);
        fault_module((uintptr_t)e->ExceptionAddress,0);
        value("ImageBase",image);
        if ((e->ExceptionCode==EXCEPTION_ACCESS_VIOLATION || e->ExceptionCode==EXCEPTION_IN_PAGE_ERROR)
            && e->NumberParameters>=2) {
            value("access (0=read 1=write 8=execute)",e->ExceptionInformation[0]);
            value("target",e->ExceptionInformation[1]);
        }
#ifdef _WIN64
        if (info->ContextRecord) {
            CONTEXT *c=info->ContextRecord;
#ifdef AK_DLM_SITES
            write_site(ak_editor_dlm_site());
#endif
            value("RIP",c->Rip); value("RSP",c->Rsp);
            value("RAX",c->Rax); value("RCX",c->Rcx); value("RDX",c->Rdx);
            value("R8",c->R8); value("R9",c->R9);
            for (unsigned i=0,n=0;i<512 && n<32;i++) {
                uintptr_t pc;
                SIZE_T got;
                if (!ReadProcessMemory(GetCurrentProcess(),(void *)(c->Rsp+i*sizeof(pc)),&pc,sizeof(pc),&got) || got!=sizeof(pc)) break;
                if (!i) { value("[RSP]",pc); fault_module(pc,1); }
                if (pc>=image && pc<limit) {
                    value("candidate stack offset",i*sizeof(pc));
                    value("candidate EXE RVA",pc-image); ++n;
                }
            }
        }
#endif
        FlushFileBuffers(journal);
        if (dump) {
            HANDLE file=CreateFileW(dump_path,GENERIC_WRITE,0,NULL,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
            if (file!=INVALID_HANDLE_VALUE) {
                MINIDUMP_EXCEPTION_INFORMATION x={GetCurrentThreadId(),info,FALSE};
                BOOL ok=dump(GetCurrentProcess(),GetCurrentProcessId(),file,MiniDumpNormal,&x,NULL,NULL);
                value("MiniDumpWriteDump",ok);
                if (!ok) value("dump error",GetLastError());
                CloseHandle(file);
                FlushFileBuffers(journal);
            }
        }
    }
    return previous_filter ? previous_filter(info) : EXCEPTION_CONTINUE_SEARCH;
}

static BOOL CALLBACK begin(PINIT_ONCE token, PVOID arg, PVOID *context)
{
    (void)token; (void)arg; (void)context;
#ifdef AK_PLAYER_LOG
    DWORD n=GetFullPathNameW(L"User\\",MAX_PATH,dump_path,NULL);
    const wchar_t format[]=L"AKPlayer-%lu-%llu.log";
#else
    DWORD n=GetTempPathW(MAX_PATH,dump_path);
    const wchar_t format[]=L"AKEditor-%lu-%llu.log";
#endif
    epoch=GetTickCount64();
    if (!n || n>=MAX_PATH) return TRUE;
    int len=swprintf(dump_path+n,96,format,(unsigned long)GetCurrentProcessId(),(unsigned long long)epoch);
    if (len<5) return TRUE;
    journal=CreateFileW(dump_path,FILE_APPEND_DATA,FILE_SHARE_READ,NULL,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
    if (journal==INVALID_HANDLE_VALUE) return TRUE;
    wcscpy(dump_path+n+len-3,L"dmp");
    image=(uintptr_t)GetModuleHandleW(NULL);
    IMAGE_NT_HEADERS *nt=(IMAGE_NT_HEADERS *)(image+((IMAGE_DOS_HEADER *)image)->e_lfanew);
    limit=image+nt->OptionalHeader.SizeOfImage;
    value("AK diagnostics v3 image size",limit-image);
    value("ImageBase",image);
    previous_filter=SetUnhandledExceptionFilter(last_fault);
    HMODULE lib=LoadLibraryExW(L"dbghelp.dll",NULL,LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (lib) dump=(__typeof__(dump))GetProcAddress(lib,"MiniDumpWriteDump");
    value("minidump available",dump!=NULL);
    return TRUE;
}
#endif

void ak_editor_event_v1(const unsigned char *event, size_t n, int32_t code)
{
    if (!n || !event || n>300) return;
#ifdef _WIN32
    static _Thread_local int registered;
    InitOnceExecuteOnce(&once,begin,NULL,NULL);
    if (journal==INVALID_HANDLE_VALUE) return;
    if (!registered) {
        ULONG reserve=65536;
        SetThreadStackGuarantee(&reserve);
        registered=1;
    }
    char line[448];
    int len=snprintf(line,sizeof(line),"%llu ms tid=%lu %.*s [%d]\r\n",
        (unsigned long long)(GetTickCount64()-epoch),(unsigned long)GetCurrentThreadId(),(int)n,(const char*)event,(int)code);
    if (len>0 && (size_t)len<sizeof(line)) append(line,(DWORD)len);
    if (n>=5 && (!memcmp(event,"View ",5) || (n>=10 && !memcmp(event,"Open graph",10)))) {
        value("fpsmonvk64 loaded",GetModuleHandleW(L"fpsmonvk64.dll")!=NULL);
    }
#else
    fprintf(stderr,"AK Editor %.*s [%d]\n",(int)n,(const char*)event,(int)code);
#endif
}

#if defined(_WIN32) && defined(AK_PLAYER_LOG)
static void __attribute__((constructor)) player_diagnostics(void)
{
    wchar_t enabled[4];
    if (GetEnvironmentVariableW(L"AK_PLAYER_DIAGNOSTICS",enabled,4)!=1 || enabled[0]!=L'1') return;
    const unsigned char tag[]="AK Player startup";
    ak_editor_event_v1(tag,sizeof(tag)-1,0);
}
#endif

#ifdef _WIN32
// One isolated Vulkan context per editor for Library, Graph and baking.
// Only graph data and pixels cross the process boundary. Neither side
// gets pointers, project paths or Vulkan handles belonging to the other side.
typedef struct {
    DWORD owner, bytes, mode, mask;
    unsigned char recipe[1048576];
    uint32_t pixels[4*65536];
} PreviewData;
static struct {
    HANDLE section, run, done, peer;
    PreviewData *view;
    int enabled;
    wchar_t graph_name[112];
} preview;
static SRWLOCK preview_lock = SRWLOCK_INIT;

static void preview_close(void)
{
    if (preview.peer) CloseHandle(preview.peer);
    if (preview.view) UnmapViewOfFile(preview.view);
    if (preview.done) CloseHandle(preview.done);
    if (preview.run) CloseHandle(preview.run);
    if (preview.section) CloseHandle(preview.section);
    preview.section=preview.peer=preview.done=preview.run=NULL;
    preview.view=NULL;
}

static int preview_open(int worker)
{
    wchar_t id[80], key[112];
    if (worker) {
        const wchar_t *arg=wcsrchr(GetCommandLineW(),L' ');
        if (!arg || !*++arg || wcslen(arg)>=80 || wcsspn(arg,L"0123456789-")!=wcslen(arg)) return 0;
        wcscpy(id,arg);
    } else {
        LARGE_INTEGER tick;
        QueryPerformanceCounter(&tick);
        swprintf(id,80,L"%lu-%lu-%llu",(unsigned long)GetCurrentProcessId(),(unsigned long)GetCurrentThreadId(),(unsigned long long)tick.QuadPart);
    }
    swprintf(key,112,L"Local\\AKTex-%ls",id);
    swprintf(preview.graph_name,112,L"%ls-graph",key);
    preview.section=worker ? OpenFileMappingW(FILE_MAP_WRITE,FALSE,key) :
        CreateFileMappingW(INVALID_HANDLE_VALUE,NULL,PAGE_READWRITE,0,sizeof(PreviewData),key);
    if (!preview.section || (!worker && GetLastError()==ERROR_ALREADY_EXISTS)) goto fail;
    preview.view=MapViewOfFile(preview.section,FILE_MAP_WRITE,0,0,sizeof(PreviewData));
    if (!preview.view) goto fail;
    wcscat(key,L"-run");
    preview.run=worker ? OpenEventW(SYNCHRONIZE,FALSE,key) : CreateEventW(NULL,FALSE,FALSE,key);
    if (!preview.run || (!worker && GetLastError()==ERROR_ALREADY_EXISTS)) goto fail;
    wcscat(key,L"-done");
    preview.done=worker ? OpenEventW(EVENT_MODIFY_STATE,FALSE,key) : CreateEventW(NULL,FALSE,FALSE,key);
    if (!preview.done || (!worker && GetLastError()==ERROR_ALREADY_EXISTS)) goto fail;
    if (worker) {
        preview.peer=OpenProcess(SYNCHRONIZE,FALSE,preview.view->owner);
        if (!preview.peer) goto fail;
        SetErrorMode(SEM_FAILCRITICALERRORS|SEM_NOGPFAULTERRORBOX|SEM_NOOPENFILEERRORBOX);
    } else {
        wchar_t exe[32768],cmd[32768];
        DWORD chars=GetModuleFileNameW(NULL,exe,32768);
        if (!chars || chars>=32600) goto fail;
        preview.view->owner=GetCurrentProcessId();
        swprintf(cmd,32768,L"\"%ls\" --ak-preview-worker %ls",exe,id);
        STARTUPINFOW si={0};
        PROCESS_INFORMATION pi={0};
        si.cb=sizeof(si);
        if (!CreateProcessW(exe,cmd,NULL,NULL,FALSE,CREATE_NO_WINDOW,NULL,NULL,&si,&pi)) goto fail;
        CloseHandle(pi.hThread);
        preview.peer=pi.hProcess;
        ak_editor_event_v1((const unsigned char*)"Library process PID",19,(int32_t)pi.dwProcessId);
    }
    return 1;
fail:
    preview_close();
    return 0;
}

// Configure the loader before opening any instance. Only the current
// editor and its children inherit these settings. Keep custom filters.
static void preview_configure(void)
{
    wchar_t allow[4];
    if (GetEnvironmentVariableW(L"AK_ALLOW_FPSMON",allow,4)==1 && allow[0]==L'1') return;
    BOOL disabled=SetEnvironmentVariableW(L"DISABLE_FPSMON_LAYER",L"1");
    const wchar_t *key=L"VK_LOADER_LAYERS_DISABLE";
    const wchar_t filter[]=L"VK_LAYER_fpsmon";
    wchar_t list[32768];
    DWORD used=GetEnvironmentVariableW(key,list,32768);
    if (used+1+sizeof(filter)/sizeof(wchar_t)<32768) {
        if (used) list[used++]=L',';
        memcpy(list+used,filter,sizeof(filter));
        if (SetEnvironmentVariableW(key,list)) disabled|=2;
    }
    const char tag[]="Vulkan FPS Monitor filter flags";
    ak_editor_event_v1((const unsigned char*)tag,sizeof(tag)-1,disabled);
}

static int preview_start(void)
{
    if (preview.peer && WaitForSingleObject(preview.peer,0)!=WAIT_TIMEOUT) preview_close();
    return preview.peer || preview_open(0);
}

static int preview_request(void)
{
    HANDLE waits[2]={preview.peer,preview.done};
    DWORD result=SetEvent(preview.run) ? WaitForMultipleObjects(2,waits,FALSE,45000) : WAIT_FAILED;
    if (result==WAIT_OBJECT_0+1) return 1;
    DWORD code=result;
    if (result==WAIT_OBJECT_0) GetExitCodeProcess(preview.peer,&code);
    else TerminateProcess(preview.peer,1460);
    const char tag[]="TEXGEN process stopped";
    ak_editor_event_v1((const unsigned char*)tag,sizeof(tag)-1,(int32_t)code);
    preview_close();
    return 0;
}

static int preview_exchange(int mode,unsigned char *recipe,size_t n,uint32_t *pixels)
{
    if (!preview.enabled) return -2;
    if (!recipe || !pixels || !n || n>sizeof(preview.view->recipe)) return -1;
    if (!preview_start()) return -1;
    PreviewData *p=preview.view;
    p->mode=mode; p->bytes=(DWORD)n; p->mask=0;
    memcpy(p->recipe,recipe,n);
    if (!preview_request()) return -1;
    if (!p->mask || p->mask>15) return 0;
    memcpy(pixels,p->pixels,mode==1 ? 9216*sizeof(uint32_t) : sizeof(p->pixels));
    return (int)p->mask;
}
#endif

int32_t ak_editor_preview_v1(int32_t op,unsigned char *recipe,size_t n,uint32_t *pixels)
{
#ifdef _WIN32
    if (!op) { preview_configure(); preview.enabled=1; return 0; }
    if (op==-1) {
        if (!preview.peer && !preview_open(1)) return -1;
        HANDLE waits[2]={preview.peer,preview.run};
        if (WaitForMultipleObjects(2,waits,FALSE,INFINITE)!=WAIT_OBJECT_0+1) return -1;
        DWORD bytes=preview.view->bytes;
        if (preview.view->mode==3) return bytes && bytes<=33554432 ? (int32_t)(2097152+bytes) : -1;
        if (!bytes || bytes>n || bytes>sizeof(preview.view->recipe)) return -1;
        memcpy(recipe,preview.view->recipe,bytes);
        return preview.view->mode==1 ? (int32_t)bytes : (int32_t)(bytes+1048576);
    }
    if (op==-2) {
        if (!preview.view || !pixels || n>15) return -1;
        if (n) memcpy(preview.view->pixels,pixels,sizeof(preview.view->pixels));
        preview.view->mask=(DWORD)n;
        return SetEvent(preview.done) ? 0 : -1;
    }
    AcquireSRWLockExclusive(&preview_lock);
    int rc=preview_exchange(op,recipe,n,pixels);
    ReleaseSRWLockExclusive(&preview_lock);
    return rc;
#else
    (void)op; (void)recipe; (void)n; (void)pixels;
    return -2;
#endif
}

// The graph staging section exists for one synchronous exchange. It is
// separate from the small catalogue mailbox. No permanent 128 MiB allocation.
int32_t ak_editor_graph_v1(int32_t op,uint32_t *words,size_t n,uint32_t *out,size_t capacity)
{
#ifdef _WIN32
    if (!op) return preview.enabled;
    if (n>33554432 || capacity>4194304 || (n && !words)) return -1;
    if (op==-1 || op==-2) {
        if (!preview.view || preview.view->mode!=3 || preview.enabled) return -1;
        int ok=0;
        if (n) {
            HANDLE section=OpenFileMappingW(FILE_MAP_WRITE,FALSE,preview.graph_name);
            if (section) {
                void *view=MapViewOfFile(section,FILE_MAP_WRITE,0,0,n*4);
                if (view) {
                    if (op==-1) memcpy(words,view,n*4);
                    else memcpy(view,words,n*4);
                    UnmapViewOfFile(view);
                    ok=1;
                }
                CloseHandle(section);
            }
        }
        if (op==-1) return ok ? 1 : 0;
        preview.view->mask=ok ? (DWORD)n : 0;
        return SetEvent(preview.done) ? 1 : -1;
    }
    if (op!=1 || !preview.enabled || !out || !capacity || !n) return -1;
    int rc=-1;
    AcquireSRWLockExclusive(&preview_lock);
    if (preview_start()) {
        size_t bytes=(n>capacity?n:capacity)*4;
        HANDLE section=CreateFileMappingW(INVALID_HANDLE_VALUE,NULL,PAGE_READWRITE,0,(DWORD)bytes,preview.graph_name);
        if (section) {
            if (GetLastError()!=ERROR_ALREADY_EXISTS) {
                void *view=MapViewOfFile(section,FILE_MAP_WRITE,0,0,bytes);
                if (view) {
                    memcpy(view,words,n*4);
                    preview.view->mode=3;
                    preview.view->bytes=(DWORD)n;
                    preview.view->mask=0;
                    if (preview_request()) {
                        rc=0;
                        if (preview.view->mask==capacity) {
                            memcpy(out,view,capacity*4);
                            rc=1;
                        }
                    }
                    UnmapViewOfFile(view);
                }
            }
            CloseHandle(section);
        }
    }
    ReleaseSRWLockExclusive(&preview_lock);
    return rc;
#else
    (void)op; (void)words; (void)n; (void)out; (void)capacity;
    return 0;
#endif
}
