// Optional Win64 editor host. The game never loads this module or WebView2.
#define UNICODE
#define _UNICODE
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlwapi.h>
#include <shlobj.h>
#include <wincrypt.h>
#include <stdint.h>
#include <stdlib.h>
#include <wchar.h>
#include "WebView2.h"

#define MAX_PACK (256u * 1024u * 1024u)
#define WM_RESULT (WM_APP + 16)
#define WM_FAILURE (WM_APP + 17)
static HMODULE module, loader;
static HWND owner, panel;
static ICoreWebView2Controller *controller;
static ICoreWebView2 *view;
static WCHAR url[8192], local[4096], *recipe;
static BYTE *packet;
static DWORD size, used;
static volatile LONG status, active;
static BOOL accepted;

static void failure(void) {
    if (panel) PostMessageW(panel, WM_FAILURE, 0, 0);
}
static void reset(void) {
    free(packet);
    packet = NULL;
    used = size = 0;
}
static void layout(void) {
    RECT r;
    if (controller && GetClientRect(panel, &r)) ICoreWebView2Controller_put_Bounds(controller, r);
}
static BOOL local_page(LPCWSTR uri) {
    WCHAR path[4096];
    DWORD n = ARRAYSIZE(path);
    if (!uri || !UrlIsW(uri, URLIS_FILEURL) || FAILED(PathCreateFromUrlW(uri, path, &n, 0))) return FALSE;
    return !_wcsicmp(path, local);
}
static HRESULT WINAPI navigation(ICoreWebView2NavigationStartingEventHandler *self, ICoreWebView2 *sender,
                                 ICoreWebView2NavigationStartingEventArgs *args) {
    LPWSTR uri = NULL;
    ICoreWebView2NavigationStartingEventArgs_get_Uri(args, &uri);
    if (!local_page(uri)) ICoreWebView2NavigationStartingEventArgs_put_Cancel(args, TRUE);
    CoTaskMemFree(uri);
    return S_OK;
}
static HRESULT WINAPI popup(ICoreWebView2NewWindowRequestedEventHandler *self, ICoreWebView2 *sender,
                            ICoreWebView2NewWindowRequestedEventArgs *args) {
    return ICoreWebView2NewWindowRequestedEventArgs_put_Handled(args, TRUE);
}
static void reply(LPCWSTR message) {
    if (view && FAILED(ICoreWebView2_PostWebMessageAsString(view, message))) failure();
}
static void receive(LPCWSTR message) {
    if (status != 0 || !message) return;
    if (!wcscmp(message, L"ready")) {
        reply(recipe ? recipe : L"{}");
        return;
    }
    if (!wcscmp(message, L"close")) {
        PostMessageW(panel, WM_CLOSE, 0, 0);
        return;
    }
    if (!wcsncmp(message, L"begin ", 6)) {
        WCHAR *end;
        unsigned long n = wcstoul(message + 6, &end, 10);
        reset();
        if (*end || n < 10 || n > MAX_PACK || !(packet = malloc(n))) goto invalid;
        size = n;
    } else if (packet && !wcsncmp(message, L"part ", 5)) {
        DWORD n = size - used;
        size_t chars = wcslen(message + 5);
        if (!chars || chars > 262144 || !n ||
            !CryptStringToBinaryW(message + 5, (DWORD)chars, CRYPT_STRING_BASE64 | CRYPT_STRING_STRICT,
                                  packet + used, &n, NULL, NULL) || !n || n > size - used) goto invalid;
        used += n;
    } else if (packet && !wcscmp(message, L"end") && size == used && !memcmp(packet, "TGE1", 4)) {
        // Publish an immutable buffer only after the last acknowledged chunk.
        ShowWindow(panel, SW_HIDE);
        EnableWindow(owner, TRUE);
        InterlockedExchange(&status, (LONG)size);
        return;
    } else goto invalid;
    reply(L"ok");
    return;
invalid:
    reset();
    reply(L"invalid");
}
static HRESULT WINAPI message(ICoreWebView2WebMessageReceivedEventHandler *self, ICoreWebView2 *sender,
                              ICoreWebView2WebMessageReceivedEventArgs *args) {
    LPWSTR uri = NULL, text = NULL;
    ICoreWebView2WebMessageReceivedEventArgs_get_Source(args, &uri);
    if (local_page(uri) && SUCCEEDED(ICoreWebView2WebMessageReceivedEventArgs_TryGetWebMessageAsString(args, &text)))
        receive(text);
    CoTaskMemFree(text);
    CoTaskMemFree(uri);
    return S_OK;
}

// One lifetime per process. WebView2 may retain handlers until its STA exits.
#define HANDLER(T, callback) \
static HRESULT WINAPI callback##_query(T *self, REFIID iid, void **out) { \
    if (!out) return E_POINTER; *out = NULL; \
    if (!IsEqualIID(iid, &IID_IUnknown) && !IsEqualIID(iid, &IID_##T)) return E_NOINTERFACE; \
    *out = self; return S_OK; \
} \
static ULONG WINAPI callback##_ref(T *self) { return 2; } \
static ULONG WINAPI callback##_release(T *self) { return 1; } \
static T##Vtbl callback##_table = {callback##_query, callback##_ref, callback##_release, callback}; \
static T callback##_listener = {&callback##_table}

HANDLER(ICoreWebView2NavigationStartingEventHandler, navigation);
HANDLER(ICoreWebView2NewWindowRequestedEventHandler, popup);
HANDLER(ICoreWebView2WebMessageReceivedEventHandler, message);

static HRESULT WINAPI connected(ICoreWebView2CreateCoreWebView2ControllerCompletedHandler *self,
                                HRESULT hr, ICoreWebView2Controller *ctrl) {
    if (!panel) return S_OK;
    if (FAILED(hr) || !ctrl) { failure(); return S_OK; }
    controller = ctrl;
    ICoreWebView2Controller_AddRef(ctrl);
    EventRegistrationToken token;
    if (FAILED(ICoreWebView2Controller_get_CoreWebView2(ctrl, &view)) ||
        FAILED(ICoreWebView2_add_NavigationStarting(view, &navigation_listener, &token)) ||
        FAILED(ICoreWebView2_add_NewWindowRequested(view, &popup_listener, &token)) ||
        FAILED(ICoreWebView2_add_WebMessageReceived(view, &message_listener, &token))) {
        failure(); return S_OK;
    }
    ICoreWebView2Settings *settings = NULL;
    if (SUCCEEDED(ICoreWebView2_get_Settings(view, &settings))) {
        ICoreWebView2Settings_put_AreHostObjectsAllowed(settings, FALSE);
        ICoreWebView2Settings_put_AreDevToolsEnabled(settings, FALSE);
        ICoreWebView2Settings_put_AreDefaultContextMenusEnabled(settings, FALSE);
        ICoreWebView2Settings_put_IsWebMessageEnabled(settings, TRUE);
        ICoreWebView2Settings_Release(settings);
    }
    layout();
    ICoreWebView2Controller_put_IsVisible(ctrl, TRUE);
    if (FAILED(ICoreWebView2_Navigate(view, url))) failure();
    return S_OK;
}
HANDLER(ICoreWebView2CreateCoreWebView2ControllerCompletedHandler, connected);

static HRESULT WINAPI environment(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *self,
                                  HRESULT hr, ICoreWebView2Environment *env) {
    if (panel && (FAILED(hr) || !env ||
        FAILED(ICoreWebView2Environment_CreateCoreWebView2Controller(env, panel, &connected_listener)))) failure();
    return S_OK;
}
HANDLER(ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, environment);

static LRESULT CALLBACK window_proc(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
    switch (msg) {
    case WM_SIZE: layout(); return 0;
    case WM_MOVE:
        if (controller) ICoreWebView2Controller_NotifyParentWindowPositionChanged(controller);
        return 0;
    case WM_RESULT:
        if (!packet) return 0;
        reset();
        if (w) { accepted = TRUE; DestroyWindow(hwnd); }
        else {
            EnableWindow(owner, FALSE);
            ShowWindow(hwnd, SW_SHOW);
            SetForegroundWindow(hwnd);
            InterlockedExchange(&status, 0);
            reply(L"retry");
        }
        return 0;
    case WM_FAILURE:
        InterlockedExchange(&status, -2);
        DestroyWindow(hwnd);
        return 0;
    case WM_CLOSE:
        if (status <= 0) DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        panel = NULL;
        EnableWindow(owner, TRUE);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, w, l);
}

typedef HRESULT (WINAPI *CreateEnvironment)(PCWSTR, PCWSTR, ICoreWebView2EnvironmentOptions *,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *);

static DWORD WINAPI run_studio(void *param) {
    WCHAR dll[4096], profile[MAX_PATH];
    DWORD count = ARRAYSIZE(url);
    BOOL com = SUCCEEDED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED));
    WNDCLASSEXW wc = {sizeof(wc)};
    wc.hInstance = module;
    wc.lpfnWndProc = window_proc;
    wc.lpszClassName = L"AKEngine.TreeGen.1";
    wc.hCursor = LoadCursorW(NULL, IDC_ARROW);
    wc.hbrBackground = GetStockObject(DKGRAY_BRUSH);
    if (!com || !GetModuleFileNameW(module, dll, ARRAYSIZE(dll)) || !PathRemoveFileSpecW(dll) ||
        wcslen(dll) > MAX_PATH-32 || !PathCombineW(local, dll, L"TreeGen.html") ||
        !PathFileExistsW(local) || FAILED(UrlCreateFromPathW(local, url, &count, 0)) ||
        !PathAppendW(dll, L"WebView2Loader.dll") ||
        FAILED(SHGetFolderPathW(NULL, CSIDL_LOCAL_APPDATA, NULL, 0, profile)) ||
        !PathAppendW(profile, L"AKEngine\\TreeGen")) goto failed;
    if (!loader) loader = LoadLibraryExW(dll, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    CreateEnvironment create = loader ? (CreateEnvironment)GetProcAddress(loader, "CreateCoreWebView2EnvironmentWithOptions") : NULL;
    if (!create || (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS)) goto failed;
    RECT rect;
    if (!GetWindowRect(owner, &rect)) goto failed;
    panel = CreateWindowExW(0, wc.lpszClassName, L"AK Engine   /   TreeGen Studio",
            WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN, rect.left, rect.top,
            max(rect.right - rect.left, 960), max(rect.bottom - rect.top, 640), owner, NULL, module, NULL);
    if (!panel) goto failed;
    EnableWindow(owner, FALSE);
    ShowWindow(panel, IsZoomed(owner) ? SW_SHOWMAXIMIZED : SW_SHOW);
    if (FAILED(create(NULL, profile, NULL, &environment_listener))) goto failed;
    MSG msg;
    while (GetMessageW(&msg, NULL, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    goto done;
failed:
    InterlockedExchange(&status, -2);
    if (panel) DestroyWindow(panel);
done:
    if (controller) ICoreWebView2Controller_Close(controller);
    if (view) ICoreWebView2_Release(view);
    if (controller) ICoreWebView2Controller_Release(controller);
    controller = NULL;
    view = NULL;
    if (com) CoUninitialize();
    reset();
    free(recipe);
    recipe = NULL;
    if (status != -2) InterlockedExchange(&status, accepted ? -3 : -1);
    InterlockedExchange(&active, 0);
    return 0;
}

// Only the DLM editor chooses a project path. No filesystem API is exposed to JS.
__declspec(dllexport) int ak_tree_studio_v1(HWND parent, unsigned op, BYTE *bytes, size_t length) {
    if (op == 0) {
        if (!IsWindow(parent) || length > 16777216 || InterlockedCompareExchange(&active, 1, 0)) return -1;
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                                (LPCWSTR)&ak_tree_studio_v1, &module)) goto error;
        if (length) {
            recipe = calloc(length+1, sizeof(WCHAR));
            if (!recipe || !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (char *)bytes, (int)length,
                                                recipe, (int)length)) goto error;
        }
        owner = parent;
        accepted = FALSE;
        status = 0;
        HANDLE thread = CreateThread(NULL, 0, run_studio, NULL, 0, NULL);
        if (!thread) goto error;
        CloseHandle(thread);
        return 0;
error:
        free(recipe); recipe = NULL;
        InterlockedExchange(&active, 0);
        return -2;
    }
    if (parent != owner) return -1;
    LONG current = InterlockedCompareExchange(&status, 0, 0);
    if (op == 1) return current;
    if (op == 2 && current > 0 && length == (size_t)current && bytes) {
        memcpy(bytes, packet, length);
        return current;
    }
    if ((op == 3 || op == 4) && current > 0) {
        InterlockedExchange(&status, 0);
        return PostMessageW(panel, WM_RESULT, op == 3, 0) ? 0 : -1;
    }
    return -1;
}
