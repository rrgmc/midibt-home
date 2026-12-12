#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "tray_shell.h"
#include "utils.h"

namespace {

bool HasArgument(const std::vector<std::string>& args, const char* name) {
  return std::find(args.begin(), args.end(), name) != args.end();
}

// Returns true when another instance already runs; that instance is asked to
// show its window (it may be hidden in the tray).
bool ActivateExistingInstance() {
  ::CreateMutexW(nullptr, TRUE, L"Local\\MidiBaton.SingleInstance");
  if (::GetLastError() != ERROR_ALREADY_EXISTS) return false;

  HWND existing =
      ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kMainWindowTitle);
  if (existing != nullptr) {
    DWORD process_id = 0;
    ::GetWindowThreadProcessId(existing, &process_id);
    ::AllowSetForegroundWindow(process_id);
    ::PostMessageW(existing, ::RegisterWindowMessageW(kShowWindowMessageName),
                   0, 0);
  }
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool start_hidden = HasArgument(command_line_arguments, "--tray");
  const bool fake = HasArgument(command_line_arguments, "--fake");
  // One host per PC: a second launch brings the running one back instead.
  // `--fake` demo instances are exempt and use their own title, so the
  // single-instance lookup never finds them.
  if (!fake && ActivateExistingInstance()) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, start_hidden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(fake ? L"MIDIBT Home (fake)" : kMainWindowTitle, origin,
                     size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
