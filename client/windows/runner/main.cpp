#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <optional>

#include "flutter_window.h"
#include "tray.h"
#include "utils.h"

namespace {

constexpr wchar_t kTitle[] = L"Reminders";

// Returns true if this is the only copy running. Otherwise shows the window of
// the other one, which may be hidden in the tray, or tells it about |button|.
bool IsOnlyInstance(bool restarted,
                    const std::optional<Tray::Button>& button) {
  // Held until the process ends.
  HANDLE mutex = ::CreateMutexW(nullptr, FALSE, L"Local\\RemindersInstance");
  if (!mutex) return true;
  // After an update, the old version is about to end.
  DWORD wait = ::WaitForSingleObject(mutex, restarted ? 15000 : 0);
  if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) return true;
  HWND window = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kTitle);
  if (window) {
    DWORD process = 0;
    ::GetWindowThreadProcessId(window, &process);
    ::AllowSetForegroundWindow(process);
    if (button) {
      ::PostMessageW(window, FlutterWindow::ButtonMessage(), button->open_link,
                     button->id);
    } else {
      ::PostMessageW(window, FlutterWindow::ShowMessage(), 0, 0);
    }
  }
  return false;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const auto button = Tray::ParseButton(command_line);
  if (!IsOnlyInstance(::wcsstr(command_line, L"--restarted"), button)) {
    return EXIT_SUCCESS;
  }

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

  // A button only needs the app in the tray.
  bool hidden = button || std::find(command_line_arguments.begin(),
                          command_line_arguments.end(),
                          "--hidden") != command_line_arguments.end();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, hidden);
  if (button) window.StartWith(*button);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(820, 720);
  if (!window.Create(kTitle, origin, size)) {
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
