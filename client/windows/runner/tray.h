#ifndef RUNNER_TRAY_H_
#define RUNNER_TRAY_H_

#include <windows.h>

#include <shellapi.h>

#include <optional>
#include <set>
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

  struct Notification {
    // A later one with the same ID takes the place of the first.
    int id;
    std::wstring title, body;
    // Without the body while the screen is locked.
    bool sensitive;
    // Only goes to the notification center.
    bool silent;
    // The buttons "Mark as read" and "Open link".
    bool can_read, has_link;
  };
  bool Notify(const Notification& notification);

  // Takes a notification out of the notification center.
  void Remove(int id);

  // Takes away the ones up to |through|, apart from those in |keep|.
  void ClearRead(const std::set<int>& keep, int through);

  // What a button's link asks for, from the command line that Windows runs.
  struct Button {
    bool open_link;
    int id;
  };
  static std::optional<Button> ParseButton(const std::wstring& command_line);

  // Whether the icon has a dot.
  void SetUnread(bool on);

  bool locked() const { return locked_; }

  // Whether all notifications leave out the body while the screen is locked.
  void SetHideText(bool on) { hide_text_ = on; }

  enum class Action { kNone, kOpen, kQuit };
  // Returns what the user wants if the message was meant for the tray.
  std::optional<Action> Handle(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  void Add();
  bool Show(const Notification& notification, bool sound);
  void UpdateIcon();
  Action ShowMenu(int x, int y);

  HWND window_;
  int icon_id_;
  HICON icon_;
  UINT taskbar_created_;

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
