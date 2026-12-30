/**
 * Copyright (c) 2012-2015, Christopher Jeffrey (MIT License)
 * Copyright (c) 2017, Daniel Imms (MIT License)
 * Copyright (c) 2024, Leroy Hopson (MIT License)
 * Copyright (c) 2024, Alexander Treml (MIT License)
 *
 * SPDX-License-Identifier: MIT
 *
 * pty.cc:
 *   This file is responsible for starting processes
 *   with pseudo-terminal file descriptors.
 *
 * See:
 *   conpty (https://github.com/microsoft/terminal/blob/main/samples/ConPTY/EchoCon/EchoCon/EchoCon.cpp)
 */

/**
 * Includes
 */

#if defined(_WIN32) && !defined(_PTY_DISABLED)

#include "pty_win.h"

#include <godot_cpp/classes/thread.hpp>
#include <godot_cpp/variant/callable_method_pointer.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include <thread>
#include <Windows.h>
#include <io.h>

#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

HRESULT CreatePseudoConsoleAndPipes(COORD, HPCON*, int&, int&);
HRESULT InitializeStartupInfoAttachedToPseudoConsole(STARTUPINFOEXW*, HPCON);
void setup_exit_callback(Callable, HANDLE);

struct DelBuf {
    int len;
    DelBuf(int len) :
            len(len) {}
    void operator()(char** p) {
        if (p == nullptr)
            return;
        for (int i = 0; i < len; i++)
            free(p[i]);
        delete[] p;
    }
};

static std::wstring to_wide(const String& s) {
    Char16String utf16 = s.utf16();
    return std::wstring(reinterpret_cast<const wchar_t*>(utf16.get_data()));
}

static bool is_cmd_exe(const String& file) {
    String name = file.get_file().to_lower();
    return name == "cmd" || name == "cmd.exe";
}

// Quotes an argument so that CommandLineToArgvW parses it back to the original.
static void append_quoted(std::wstring& cmd, const std::wstring& arg) {
    if (!arg.empty() && arg.find_first_of(L" \t\n\v\"") == std::wstring::npos) {
        cmd += arg;
        return;
    }
    cmd += L'"';
    size_t backslashes = 0;
    for (wchar_t c : arg) {
        if (c == L'\\') {
            backslashes++;
            continue;
        }
        if (c == L'"')
            cmd.append(backslashes * 2 + 1, L'\\');
        else
            cmd.append(backslashes, L'\\');
        backslashes = 0;
        cmd += c;
    }
    cmd.append(backslashes * 2, L'\\');
    cmd += L'"';
}

Dictionary PTYWin::fork(
        const String& p_file,
        const PackedStringArray& p_args,
        const PackedStringArray& p_env,
        const String& p_cwd,
        const int& p_cols,
        const int& p_rows,
        const int& p_uid,
        const int& p_gid,
        const bool& p_utf8,
        const String& p_helper_path,
        const Callable& p_on_exit) {
    Dictionary result;

    // env block (see: https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessw)
    std::wstring env_block;
    for (int i = 0; i < p_env.size(); i++) {
        env_block += to_wide(p_env[i]);
        env_block += L'\0';
    }
    env_block += L'\0';

    std::wstring cwd_ = to_wide(p_cwd);

    // Determine required size of Pseudo Console
    COORD winp{};
    winp.X = p_cols;
    winp.Y = p_rows;

    int uid = p_uid;
    int gid = p_gid;

    std::string helper_path = p_helper_path.utf8().get_data();

    // Aggregate file and args into command string
    std::wstring cmd;
    append_quoted(cmd, to_wide(p_file));
    bool raw = false;
    for (int i = 0; i < p_args.size(); i++) {
        cmd += L' ';
        std::wstring arg = to_wide(p_args[i]);
        // cmd.exe does not parse what follows /c or /k like other programs do.
        if (raw)
            cmd += arg;
        else
            append_quoted(cmd, arg);
        if (is_cmd_exe(p_file) && (arg == L"/c" || arg == L"/C" || arg == L"/k" || arg == L"/K"))
            raw = true;
    }
    LPWSTR lpcmd = cmd.data();

    HRESULT ret{ E_UNEXPECTED };
    HPCON hPC{ INVALID_HANDLE_VALUE };

    //  Create the Pseudo Console and pipes to it
    int fd{ -1 };
    int fd_out{ -1 };
    ret = CreatePseudoConsoleAndPipes(winp, &hPC, fd, fd_out);

    if (S_OK != ret) {
        result["error"] = ERR_CANT_FORK;
        return result;
    }

    // Initialize the necessary startup info struct
    STARTUPINFOEXW startupInfo{};
    if (S_OK != InitializeStartupInfoAttachedToPseudoConsole(&startupInfo, hPC)) {
        if (startupInfo.lpAttributeList)
            free(startupInfo.lpAttributeList);
        result["error"] = ERR_UNCONFIGURED;
        return result;
    }

    PROCESS_INFORMATION pi{};
    ret = CreateProcessW(
                  NULL, // No module name - use Command Line
                  lpcmd, // Command Line
                  NULL, // Process handle not inheritable
                  NULL, // Thread handle not inheritable
                  FALSE, // Inherit handles
                  EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT, // Creation flags
                  env_block.data(),
                  cwd_.empty() ? NULL : cwd_.c_str(),
                  &startupInfo.StartupInfo, // Pointer to STARTUPINFO
                  &pi) // Pointer to PROCESS_INFORMATION
            ? S_OK
            : GetLastError();

    DeleteProcThreadAttributeList(startupInfo.lpAttributeList);
    free(startupInfo.lpAttributeList);

    // Check if CreateProcess failed
    if (ret != S_OK) {
        DWORD error = (ret == E_UNEXPECTED) ? GetLastError() : static_cast<DWORD>(ret);
        godot::UtilityFunctions::printerr(
                "CreateProcess failed! Command: ", p_file, ", Error code: ", String::num_int64(error), ", CWD: ", p_cwd);
        result["error"] = ERR_CANT_FORK;
        return result;
    }

    result["fd"] = fd;
    result["fd_out"] = fd_out;
    result["pid"] = static_cast<int64_t>(pi.dwProcessId);
    // TODO there is no equivalent to ptsname under windows. If this value is needed to support certain use cases, a workaround needs to be found
    result["pty"] = "ConPTY";
    result["hpc"] = reinterpret_cast<int64_t>(hPC);

    // Set up process exit callback.
    Callable cb = p_on_exit;
    CloseHandle(pi.hThread);
    setup_exit_callback(cb, pi.hProcess);
    result["error"] = OK;

    return result;
}

Dictionary PTYWin::open(
        const int& p_cols,
        const int& p_rows) {
    HRESULT ret{ E_UNEXPECTED };
    Dictionary result;
    result["error"] = FAILED;

    // TODO since the ConPTY API differs in many aspects from the unix PTY, this would need to look somewhat different
    // Not currently supported because unsure about how the interface should look, and what the use cases are.
    godot::UtilityFunctions::printerr("Not supported under windows!");

    return result;
}

// Undocumented layout behind HPCON (see https://github.com/Biswa96/XConPty).
struct HPCON_INTERNAL {
    HANDLE hSignal;
    HANDLE hPtyReference;
    HANDLE hConHostProcess;
};

static DWORD WINAPI close_pseudo_console_thread(LPVOID hpc) {
    ClosePseudoConsole(reinterpret_cast<HPCON>(hpc));
    return 0;
}

void PTYWin::close(uint64_t hpc) {
    HANDLE conhost = reinterpret_cast<HPCON_INTERNAL*>(hpc)->hConHostProcess;
    DWORD conhost_pid = GetProcessId(conhost);

    // Before Windows 11 24H2, ClosePseudoConsole waits for the console host to
    // exit, and the host sometimes never does. Give it a second, then end it.
    HANDLE conhost_dup = NULL;
    DuplicateHandle(GetCurrentProcess(), conhost, GetCurrentProcess(), &conhost_dup, PROCESS_TERMINATE | SYNCHRONIZE, FALSE, 0);
    HANDLE closer = CreateThread(NULL, 0, close_pseudo_console_thread, reinterpret_cast<LPVOID>(hpc), 0, NULL);
    if (closer == NULL) {
        ClosePseudoConsole(reinterpret_cast<HPCON>(hpc));
    } else {
        if (WaitForSingleObject(closer, 1000) == WAIT_TIMEOUT && conhost_dup != NULL)
            TerminateProcess(conhost_dup, 1);
        WaitForSingleObject(closer, INFINITE);
        CloseHandle(closer);
    }
    if (conhost_dup != NULL)
        CloseHandle(conhost_dup);

    // Some Windows builds leave the console host's process handle open.
    if (conhost_pid != 0 && GetProcessId(conhost) == conhost_pid)
        CloseHandle(conhost);
}

// TODO(ast) repeatedly resizing sometimes crashes the terminal
void PTYWin::resize(
        int64_t p_hpc,
        const int& p_cols,
        const int& p_rows) {
    COORD winp{};
    winp.X = p_cols;
    winp.Y = p_rows;

    HPCON hpc = reinterpret_cast<HPCON>(p_hpc);
    HRESULT hr = ResizePseudoConsole(hpc, winp);
    if (FAILED(hr)) {
        DWORD err = GetLastError();
        godot::UtilityFunctions::printerr("ResizePseudoConsole failed. HRESULT: ", String::num_int64(hr), ", GetLastError: ", String::num_int64(err));
    }
}

/** 
 * Derived from https://github.com/microsoft/terminal/blob/main/samples/ConPTY/EchoCon/EchoCon/EchoCon.cpp
 * Copyright (c) Microsoft Corporation (MIT License)
 *
 * SPDX-License-Identifier: MIT
 * **/
HRESULT CreatePseudoConsoleAndPipes(COORD size, HPCON* phPC, int& pFd, int& pFd_out) {
    HRESULT hr{ E_UNEXPECTED };

    // Generate unique pipe names using process id and tick count
    DWORD pid = GetCurrentProcessId();
    DWORD ticks = GetTickCount();
    wchar_t pipe_name_in[128];
    wchar_t pipe_name_out[128];
    swprintf(pipe_name_in, 128, L"\\\\.\\pipe\\godot_conpty_pipe_%lu_%lu_in", (unsigned long)pid, (unsigned long)ticks);
    swprintf(pipe_name_out, 128, L"\\\\.\\pipe\\godot_conpty_pipe_%lu_%lu_out", (unsigned long)pid, (unsigned long)ticks);

    // Create bidirectional named pipes. Only one direction will be used on each.
    // This is done to achieve compatibility with pty.cpp since uv_pipe_open only works on named pipes
    HANDLE hPipeIn = INVALID_HANDLE_VALUE;
    HANDLE hPipeOut = INVALID_HANDLE_VALUE;
    HANDLE hPipeInFile = INVALID_HANDLE_VALUE;
    HANDLE hPipeOutFile = INVALID_HANDLE_VALUE;
    bool hPC_created = false;

    hPipeIn = CreateNamedPipeW(
            pipe_name_in,
            PIPE_ACCESS_DUPLEX,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
            1, // Max instances
            4096,
            4096, // Out/in buffer size
            0, // Default timeout
            NULL // Default security
    );

    if (hPipeIn == INVALID_HANDLE_VALUE) {
        hr = HRESULT_FROM_WIN32(GetLastError());
        goto cleanup;
    }

    hPipeOut = CreateNamedPipeW(
            pipe_name_out,
            PIPE_ACCESS_DUPLEX,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
            1,
            4096,
            4096,
            0,
            NULL);

    if (hPipeOut == INVALID_HANDLE_VALUE) {
        hr = HRESULT_FROM_WIN32(GetLastError());
        goto cleanup;
    }

    // Connect to the named pipes
    hPipeInFile = CreateFileW(
            pipe_name_in,
            GENERIC_READ | GENERIC_WRITE,
            0,
            NULL,
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED,
            NULL);

    if (hPipeInFile == INVALID_HANDLE_VALUE) {
        hr = HRESULT_FROM_WIN32(GetLastError());
        goto cleanup;
    }

    hPipeOutFile = CreateFileW(
            pipe_name_out,
            GENERIC_READ | GENERIC_WRITE,
            0,
            NULL,
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED,
            NULL);

    if (hPipeOutFile == INVALID_HANDLE_VALUE) {
        hr = HRESULT_FROM_WIN32(GetLastError());
        goto cleanup;
    }

    // Create the Pseudo Console
    hr = CreatePseudoConsole(size, hPipeOut, hPipeIn, 0, phPC);

    if (FAILED(hr)) {
        goto cleanup;
    }
    hPC_created = true;

    // Convert HANDLE to C file descriptor
    int fd = _open_osfhandle((intptr_t)hPipeInFile, 0);
    if (fd == -1) {
        hr = HRESULT_FROM_WIN32(GetLastError());
        goto cleanup;
    }

    pFd = fd;
    hPipeInFile = INVALID_HANDLE_VALUE; // Ownership transferred to fd

    fd = _open_osfhandle((intptr_t)hPipeOutFile, 0);
    if (fd == -1) {
        hr = HRESULT_FROM_WIN32(GetLastError());
        goto cleanup;
    }

    pFd_out = fd;
    hPipeOutFile = INVALID_HANDLE_VALUE; // Ownership transferred

    hr = S_OK;

cleanup:
    // Only close handles that are still valid and not transferred
    if (hPipeIn != INVALID_HANDLE_VALUE)
        CloseHandle(hPipeIn);
    if (hPipeOut != INVALID_HANDLE_VALUE)
        CloseHandle(hPipeOut);
    if (hPipeInFile != INVALID_HANDLE_VALUE)
        CloseHandle(hPipeInFile);
    if (hPipeOutFile != INVALID_HANDLE_VALUE)
        CloseHandle(hPipeOutFile);
    if (FAILED(hr) && hPC_created && phPC)
        ClosePseudoConsole(*phPC);

    return hr;
}

/** 
 * Copied from https://github.com/microsoft/terminal/blob/main/samples/ConPTY/EchoCon/EchoCon/EchoCon.cpp
 * Copyright (c) Microsoft Corporation (MIT License)
 *
 * SPDX-License-Identifier: MIT
 * **/
// Initializes the specified startup info struct with the required properties and
// updates its thread attribute list with the specified ConPTY handle
HRESULT InitializeStartupInfoAttachedToPseudoConsole(STARTUPINFOEXW* pStartupInfo, HPCON hPC) {
    HRESULT hr{ E_UNEXPECTED };

    if (pStartupInfo) {
        SIZE_T attrListSize{};

        pStartupInfo->StartupInfo.cb = sizeof(STARTUPINFOEXW);

        // Do not let the child pick up this process's standard handles. If they are redirected
        // (a file, a pipe, CI logging) the child would otherwise write there instead of to the
        // pseudoconsole.
        pStartupInfo->StartupInfo.dwFlags |= STARTF_USESTDHANDLES;
        pStartupInfo->StartupInfo.hStdInput = NULL;
        pStartupInfo->StartupInfo.hStdOutput = NULL;
        pStartupInfo->StartupInfo.hStdError = NULL;

        // Get the size of the thread attribute list.
        InitializeProcThreadAttributeList(NULL, 1, 0, &attrListSize);

        // Allocate a thread attribute list of the correct size
        pStartupInfo->lpAttributeList =
                reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(malloc(attrListSize));

        // Initialize thread attribute list
        if (pStartupInfo->lpAttributeList && InitializeProcThreadAttributeList(pStartupInfo->lpAttributeList, 1, 0, &attrListSize)) {
            // Set Pseudo Console attribute
            hr = UpdateProcThreadAttribute(
                         pStartupInfo->lpAttributeList,
                         0,
                         PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE,
                         hPC,
                         sizeof(HPCON),
                         NULL,
                         NULL)
                    ? S_OK
                    : HRESULT_FROM_WIN32(GetLastError());
        } else {
            hr = HRESULT_FROM_WIN32(GetLastError());
        }
    }
    return hr;
}

void setup_exit_callback(Callable cb, HANDLE process) {
    std::thread([cb, process]() {
        DWORD exit_code = 0;
        WaitForSingleObject(process, INFINITE);
        GetExitCodeProcess(process, &exit_code);
        CloseHandle(process);
        cb.call_deferred(static_cast<int>(exit_code), 0);
    }).detach();
}

#endif
