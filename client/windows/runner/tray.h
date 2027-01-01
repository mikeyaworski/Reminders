#ifndef RUNNER_TRAY_H_
#define RUNNER_TRAY_H_

#include <windows.h>

#include <shellapi.h>

#include <optional>
#include <string>

// The icon next to the clock, which keeps the app running without a window,
// and the notifications, which Windows shows on behalf of that icon.
class Tray {
 public:
  explicit Tray(HWND window);
  ~Tray();

  bool Notify(const std::wstring& title, const std::wstring& body);

  enum class Action { kNone, kOpen, kQuit };
  // Returns what the user wants if the message was meant for the tray.
  std::optional<Action> Handle(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void Add();
  Action ShowMenu(int x, int y);

  HWND window_;
  HICON icon_;
  UINT taskbar_created_;
};

// Keeps text in the user's profile, encrypted so that only they can read it.
std::optional<std::string> LoadStore();
bool SaveStore(const std::string& text);

#endif  // RUNNER_TRAY_H_
