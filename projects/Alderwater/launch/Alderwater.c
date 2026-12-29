#define UNICODE 1
#define _UNICODE 1
#define WIN32_LEAN_AND_MEAN
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <knownfolders.h>
#include <strsafe.h>

#define CAP 32768
static WCHAR root[CAP], runtime[CAP], directory[CAP], logfile[CAP], command[CAP];

static int problem(LPCWSTR reason, LPCWSTR detail, DWORD code)
{
    static WCHAR text[CAP + 1024];
    StringCchPrintfW(text, ARRAYSIZE(text), L"%ls\n\n%ls\n\nКод 0x%08lX", reason, detail, code);
    MessageBoxW(NULL, text, L"Alderwater", MB_OK | MB_ICONERROR | MB_SETFOREGROUND);
    return 1;
}

static BOOL folder(LPCWSTR path)
{
    if (CreateDirectoryW(path, NULL)) return TRUE;
    if (GetLastError() != ERROR_ALREADY_EXISTS) return FALSE;
    DWORD attr = GetFileAttributesW(path);
    if (attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_DIRECTORY)) return TRUE;
    SetLastError(ERROR_DIRECTORY);
    return FALSE;
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR cmd, int show)
{
    (void)inst; (void)prev; (void)cmd; (void)show;
    int count = 0;
    LPWSTR *argv = CommandLineToArgvW(GetCommandLineW(), &count);
    if (!argv) return problem(L"Не удалось прочитать параметры запуска.", L"", GetLastError());
    LPCWSTR name = NULL;
    if (count == 1) name = L"Alderwater";
    if (count == 2 && !lstrcmpiW(argv[1], L"Dawn")) name = L"Dawn";
    if (count == 2 && !lstrcmpiW(argv[1], L"Oak")) name = L"Oak";
    if (count == 2 && !lstrcmpiW(argv[1], L"Field")) name = L"Field";
    LocalFree(argv);
    if (!name) return problem(L"Неизвестный параметр запуска.",
        L"Запустите Alderwater.exe без параметров, с параметром Dawn, Oak или Field.", ERROR_BAD_ARGUMENTS);

    DWORD len = GetModuleFileNameW(NULL, root, CAP);
    if (!len || len >= CAP) return problem(L"Не удалось определить путь к проекту.", L"", GetLastError());
    WCHAR *tail = wcsrchr(root, L'\\');
    if (!tail) return problem(L"Не удалось определить папку проекта.", root, ERROR_BAD_PATHNAME);
    tail[1] = 0;
    if (FAILED(StringCchPrintfW(runtime, CAP, L"%lsRuntime\\ak_player.exe", root)))
        return problem(L"Слишком длинный путь к плееру.", root, ERROR_FILENAME_EXCED_RANGE);
    if (!SetCurrentDirectoryW(root)) return problem(L"Папка проекта недоступна.", root, GetLastError());

    WCHAR scene[64];
    StringCchPrintfW(scene, ARRAYSIZE(scene), L"Scenes\\%ls.akscene", name);
    LPCWSTR required[] = { runtime, scene, L"project.aksettings", L"Assets" };
    for (size_t i = 0; i < ARRAYSIZE(required); ++i) {
        DWORD attr = GetFileAttributesW(required[i]);
        if (attr == INVALID_FILE_ATTRIBUTES || (!!(attr & FILE_ATTRIBUTE_DIRECTORY) != (i == 3)))
            return problem(L"Распакуйте архив целиком. В проекте отсутствует файл или папка.",
                           required[i], attr == INVALID_FILE_ATTRIBUTES ? GetLastError() : ERROR_INVALID_DATA);
    }

    PWSTR local = NULL;
    HRESULT hr = SHGetKnownFolderPath(&FOLDERID_LocalAppData, KF_FLAG_CREATE, NULL, &local);
    if (FAILED(hr)) return problem(L"Не удалось определить папку данных пользователя.", L"LocalAppData", (DWORD)hr);
    hr = StringCchPrintfW(directory, CAP, L"%ls\\Alderwater", local);
    CoTaskMemFree(local);
    if (FAILED(hr) || FAILED(StringCchPrintfW(logfile, CAP, L"%ls\\%ls\\Player.log", directory, name)))
        return problem(L"Слишком длинный путь к журналу.", L"LocalAppData", ERROR_FILENAME_EXCED_RANGE);
    if (!folder(directory)) return problem(L"Не удалось создать папку данных.", directory, GetLastError());
    StringCchCatW(directory, CAP, L"\\");
    StringCchCatW(directory, CAP, name);
    if (!folder(directory)) return problem(L"Не удалось создать папку сцены.", directory, GetLastError());

    hr = StringCchPrintfW(command, CAP, L"\"%ls\" \"%ls\" --assets Assets --settings project.aksettings "
        L"--user-dir \"%ls\" --walk --renderer vulkan-deferred --workers 4 --no-vt", runtime, scene, directory);
    if (FAILED(hr)) return problem(L"Слишком длинная команда запуска.", root, ERROR_FILENAME_EXCED_RANGE);

    SECURITY_ATTRIBUTES security = {sizeof(security), NULL, TRUE};
    HANDLE log = CreateFileW(logfile, GENERIC_WRITE, FILE_SHARE_READ, &security, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (log == INVALID_HANDLE_VALUE)
        return problem(L"Не удалось открыть журнал. Возможно, эта сцена уже запущена.", logfile, GetLastError());
    HANDLE input = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, &security, OPEN_EXISTING, 0, NULL);
    if (input == INVALID_HANDLE_VALUE) {
        DWORD code = GetLastError();
        CloseHandle(log);
        return problem(L"Ошибка подготовки плеера.", L"NUL", code);
    }
    STARTUPINFOW startup = {0};
    PROCESS_INFORMATION process = {0};
    startup.cb = sizeof(startup);
    startup.dwFlags = STARTF_USESTDHANDLES;
    startup.hStdInput = input;
    startup.hStdOutput = startup.hStdError = log;
    BOOL ok = CreateProcessW(runtime, command, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, root, &startup, &process);
    DWORD code = ok ? 0 : GetLastError();
    CloseHandle(input);
    CloseHandle(log);
    if (!ok) return problem(L"Не удалось запустить плеер.", runtime, code);
    CloseHandle(process.hThread);
    if (WaitForSingleObject(process.hProcess, INFINITE) != WAIT_OBJECT_0 ||
        !GetExitCodeProcess(process.hProcess, &code)) code = GetLastError();
    CloseHandle(process.hProcess);
    if (code) problem(L"Плеер завершился с ошибкой. Подробности смотрите в журнале.", logfile, code);
    return (int)code;
}
