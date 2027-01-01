#ifndef RUNNER_TRAY_H_
#define RUNNER_TRAY_H_

#include <windows.h>

#include <shellapi.h>

#include <optional>
#include <string>
#include <vector>

// The icon next to the clock, which keeps the app running without a window,
// and the notifications, which Windows shows on behalf of that icon.
class Tray {
 public:
  explicit Tray(HWND window);
  ~Tray();

  // Shows the icon with this resource ID from now on.
  void SetIcon(int id);

  // A later one with the same |id| takes the place of the first.
  // Without the body while the screen is locked if |sensitive|. If |silent|, it
  // only goes to the notification center, and the icon gets a dot.
  bool Notify(int id, const std::wstring& title, const std::wstring& body,
              bool sensitive, bool silent);

  // Takes the dot away if the window is open.
  void Seen();

  // Whether all notifications leave out the body while the screen is locked.
  void SetHideText(bool on) { hide_text_ = on; }

  enum class Action { kNone, kOpen, kQuit };
  // Returns what the user wants if the message was meant for the tray.
  std::optional<Action> Handle(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void Add();
  bool Show(int id, const std::wstring& title, const std::wstring& body,
            bool sound, bool popup);
  void SetUnread(bool on);
  void UpdateIcon();
  Action ShowMenu(int x, int y);

  HWND window_;
  int icon_id_;
  HICON icon_;
  UINT taskbar_created_;

  struct Notification {
    int id;
    std::wstring title, body;
    bool silent;
  };
  // Came while the screen was locked, and are shown in full afterwards.
  std::vector<Notification> hidden_;
  bool hide_text_ = false, locked_ = false, unread_ = false;
};

// Keeps text in the user's profile, encrypted so that only they can read it.
// |name| is the file's name.
std::optional<std::string> LoadSecret(const wchar_t* name);
bool SaveSecret(const wchar_t* name, const std::string& text);
void DeleteSecret(const wchar_t* name);

#endif  // RUNNER_TRAY_H_
