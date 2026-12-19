// Editor-only, process-local diagnostics. Never write into a scene or project.
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#ifdef _WIN32
#include <windows.h>
static HANDLE journal = INVALID_HANDLE_VALUE;
static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
static ULONGLONG epoch;
static LPTOP_LEVEL_EXCEPTION_FILTER previous_filter;

static LONG WINAPI last_fault(EXCEPTION_POINTERS *info)
{
    // Avoid the CRT, allocation and loader lookups on the faulting thread.
    if (journal != INVALID_HANDLE_VALUE && info && info->ExceptionRecord) {
        char row[] = "Unhandled code=0x00000000 address=0x0000000000000000\r\n";
        const char *hex="0123456789abcdef";
        unsigned code=info->ExceptionRecord->ExceptionCode;
        uintptr_t addr=(uintptr_t)info->ExceptionRecord->ExceptionAddress;
        for (int i=0;i<8;i++) row[24-i]=hex[(code>>(4*i))&15];
        for (int i=0;i<16;i++) row[51-i]=hex[(addr>>(4*i))&15];
        DWORD written;
        WriteFile(journal,row,sizeof(row)-1,&written,NULL);
    }
    return previous_filter ? previous_filter(info) : EXCEPTION_CONTINUE_SEARCH;
}

static BOOL CALLBACK begin(PINIT_ONCE token, PVOID arg, PVOID *context)
{
    (void)token; (void)arg; (void)context;
    wchar_t path[MAX_PATH+96];
    DWORD n=GetTempPathW(MAX_PATH,path);
    epoch=GetTickCount64();
    if (!n || n>=MAX_PATH) return TRUE;
    swprintf(path+n,96,L"AKEditor-%lu-%llu.log",(unsigned long)GetCurrentProcessId(),(unsigned long long)epoch);
    journal=CreateFileW(path,FILE_APPEND_DATA,FILE_SHARE_READ,NULL,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,NULL);
    if (journal != INVALID_HANDLE_VALUE) previous_filter=SetUnhandledExceptionFilter(last_fault);
    return TRUE;
}
#endif

void ak_editor_event_v1(const unsigned char *event, size_t n, int32_t code)
{
    if (!n || !event || n>300) return;
#ifdef _WIN32
    InitOnceExecuteOnce(&once,begin,NULL,NULL);
    if (journal==INVALID_HANDLE_VALUE) return;
    char line[448];
    int len=snprintf(line,sizeof(line),"%llu ms tid=%lu %.*s [%d]\r\n",
        (unsigned long long)(GetTickCount64()-epoch),(unsigned long)GetCurrentThreadId(),(int)n,(const char*)event,(int)code);
    DWORD written;
    if (len>0 && (size_t)len<sizeof(line)) WriteFile(journal,line,(DWORD)len,&written,NULL);
#else
    fprintf(stderr,"AK Editor %.*s [%d]\n",(int)n,(const char*)event,(int)code);
#endif
}
