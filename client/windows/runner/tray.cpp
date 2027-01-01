#include "tray.h"

#include <dpapi.h>
#include <shlobj.h>
#include <windowsx.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.UI.Notifications.h>
#include <wtsapi32.h>

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <vector>

#include "resource.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kIconId = 1;
enum : UINT { kMenuOpen = 1, kMenuStartup, kMenuQuit };

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunName[] = L"Reminders";

// Names the app to Windows' notifications, and is also the kind of link that a
// click on one of them opens.
constexpr wchar_t kAppId[] = L"com.mikeyaworski.reminders";

std::wstring ProgramPath() {
  wchar_t path[MAX_PATH] = {};
  ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  return path;
}

// Starts without showing the window.
std::wstring StartupCommand() {
  return L"\"" + ProgramPath() + L"\" --hidden";
}

void SetClassesValue(const std::wstring& key, const wchar_t* name,
                     const std::wstring& value) {
  ::RegSetKeyValueW(HKEY_CURRENT_USER, (L"Software\\Classes\\" + key).c_str(),
                    name, REG_SZ, value.c_str(),
                    static_cast<DWORD>((value.size() + 1) * 2));
}

// Windows only tells a running program about clicks on a notification until
// that moves to the notification center. Opening a link works from there too,
// even after the app was quit. The link starts a second copy of the app, which
// brings the first one to the front or tells it which button was clicked; see
// main.cpp. Web pages can open these links too, so they must stay harmless.
void RegisterForToasts() {
  const std::wstring program = ProgramPath(), id = kAppId;
  const auto icon =
      std::filesystem::path(program).parent_path() / L"data" / L"icon.png";
  SetClassesValue(L"AppUserModelId\\" + id, L"DisplayName", L"Reminders");
  SetClassesValue(L"AppUserModelId\\" + id, L"IconUri", icon.wstring());
  SetClassesValue(id, nullptr, L"URL:Reminders");
  SetClassesValue(id, L"URL Protocol", L"");
  SetClassesValue(id + L"\\shell\\open\\command", nullptr,
                  L"\"" + program + L"\" \"%1\"");
}

bool StartsWithWindows() {
  wchar_t value[MAX_PATH + 32] = {};
  DWORD size = sizeof(value);
  return ::RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunName, RRF_RT_REG_SZ,
                        nullptr, value, &size) == ERROR_SUCCESS &&
         StartupCommand() == value;
}

void SetStartsWithWindows(bool on) {
  if (on) {
    std::wstring command = StartupCommand();
    ::RegSetKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunName, REG_SZ,
                      command.c_str(),
                      static_cast<DWORD>((command.size() + 1) * 2));
  } else {
    ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunName);
  }
}

// Cuts text that is too long, without leaving half of an emoji.
template <size_t N>
void Fill(wchar_t (&to)[N], std::wstring text) {
  if (text.size() >= N) {
    text.resize(N - 2);
    if (IS_HIGH_SURROGATE(text.back())) text.pop_back();
    text += L'\u2026';
  }
  ::wcscpy_s(to, text.c_str());
}

constexpr wchar_t kReadLink[] = L":read-", kOpenLink[] = L":link-";

std::wstring ButtonXml(const wchar_t* text, const wchar_t* link, int id) {
  return std::wstring(L"<action activationType='protocol' content='") + text +
         L"' arguments='" + kAppId + link + std::to_wstring(id) + L"'/>";
}

bool ShowToast(const Tray::Notification& n, bool sound) {
  using namespace winrt::Windows::UI::Notifications;
  // Windows refuses notifications of more than 5 KB.
  wchar_t short_body[1000] = {};
  Fill(short_body, n.body);
  std::wstring buttons;
  if (n.can_read) buttons += ButtonXml(L"Mark as read", kReadLink, n.id);
  if (n.has_link) buttons += ButtonXml(L"Open link", kOpenLink, n.id);
  try {
    winrt::Windows::Data::Xml::Dom::XmlDocument xml;
    xml.LoadXml(std::wstring(L"<toast activationType='protocol' launch='") +
                kAppId +
                L":open'><visual><binding template='ToastGeneric'><text/>"
                L"<text/></binding></visual><actions>" + buttons +
                L"</actions>" +
                (sound ? L"" : L"<audio silent='true'/>") + L"</toast>");
    auto texts = xml.GetElementsByTagName(L"text");
    texts.Item(0).AppendChild(xml.CreateTextNode(n.title));
    texts.Item(1).AppendChild(xml.CreateTextNode(short_body));
    ToastNotification toast(xml);
    toast.Tag(winrt::to_hstring(n.id));
    toast.Group(L"reminders");
    toast.SuppressPopup(n.silent);
    ToastNotificationManager::CreateToastNotifier(kAppId).Show(toast);
    return true;
  } catch (const winrt::hresult_error&) {
    return false;
  }
}

std::filesystem::path SecretPath(const wchar_t* name) {
  PWSTR folder = nullptr;
  std::filesystem::path path;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                       &folder))) {
    path = std::filesystem::path(folder) / L"Reminders" / name;
  }
  ::CoTaskMemFree(folder);
  return path;
}

// Draws a red dot into the corner of |icon|. Gives null if that fails.
HICON WithDot(HICON icon) {
  ICONINFO info = {};
  if (!::GetIconInfo(icon, &info)) return nullptr;
  HICON result = nullptr;
  BITMAP bitmap = {};
  if (info.hbmColor &&
      ::GetObjectW(info.hbmColor, sizeof(bitmap), &bitmap) != 0) {
    const int width = bitmap.bmWidth, height = bitmap.bmHeight;
    BITMAPINFO format = {};
    format.bmiHeader.biSize = sizeof(format.bmiHeader);
    format.bmiHeader.biWidth = width;
    format.bmiHeader.biHeight = -height;  // From the top.
    format.bmiHeader.biPlanes = 1;
    format.bmiHeader.biBitCount = 32;
    format.bmiHeader.biCompression = BI_RGB;
    std::vector<DWORD> pixels(static_cast<size_t>(width) * height);
    HDC screen = ::GetDC(nullptr);
    if (::GetDIBits(screen, info.hbmColor, 0, height, pixels.data(), &format,
                    DIB_RGB_COLORS) != 0) {
      const double radius = width * 0.28, gap = (std::max)(1.0, width / 12.0);
      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          const double distance = std::hypot(x + 0.5 - (width - radius),
                                             y + 0.5 - (height - radius));
          // How much of the pixel is inside of a circle.
          auto inside = [&](double r) {
            return std::clamp(r - distance + 0.5, 0.0, 1.0);
          };
          DWORD& pixel = pixels[static_cast<size_t>(y) * width + x];
          if (inside(radius) > 0) {
            pixel = static_cast<DWORD>(inside(radius) * 255) << 24 | 0xF23F43;
          } else {
            // Nothing around the dot, so that it also stands out on red.
            const double alpha = (pixel >> 24) * (1 - inside(radius + gap));
            pixel = static_cast<DWORD>(alpha) << 24 | (pixel & 0xFFFFFF);
          }
        }
      }
      if (::SetDIBits(screen, info.hbmColor, 0, height, pixels.data(), &format,
                      DIB_RGB_COLORS) != 0) {
        result = ::CreateIconIndirect(&info);
      }
    }
    ::ReleaseDC(nullptr, screen);
  }
  if (info.hbmColor) ::DeleteObject(info.hbmColor);
  ::DeleteObject(info.hbmMask);
  return result;
}

HICON LoadTrayIcon(int id) {
  return static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(id), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON), 0));
}

}  // namespace

Tray::Tray(HWND window)
    : window_(window),
      icon_id_(IDI_APP_ICON),
      icon_(LoadTrayIcon(IDI_APP_ICON)),
      taskbar_created_(::RegisterWindowMessageW(L"TaskbarCreated")) {
  Add();
  RegisterForToasts();
  ::WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION);
}

Tray::~Tray() {
  ::WTSUnRegisterSessionNotification(window_);
  NOTIFYICONDATAW data = {sizeof(data)};
  data.hWnd = window_;
  data.uID = kIconId;
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  ::DestroyIcon(icon_);
}

void Tray::Add() {
  NOTIFYICONDATAW data = {sizeof(data)};
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kTrayMessage;
  data.hIcon = icon_;
  Fill(data.szTip, L"Reminders");
  ::Shell_NotifyIconW(NIM_ADD, &data);
  data.uVersion = NOTIFYICON_VERSION_4;
  ::Shell_NotifyIconW(NIM_SETVERSION, &data);
}

void Tray::SetIcon(int id) {
  icon_id_ = id;
  UpdateIcon();
}

void Tray::SetUnread(bool on) {
  if (unread_ == on) return;
  unread_ = on;
  UpdateIcon();
}

void Tray::UpdateIcon() {
  HICON fresh = LoadTrayIcon(icon_id_);
  if (!fresh) return;
  if (unread_) {
    if (HICON dotted = WithDot(fresh)) {
      ::DestroyIcon(fresh);
      fresh = dotted;
    }
  }
  NOTIFYICONDATAW data = {sizeof(data)};
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = NIF_ICON;
  data.hIcon = fresh;
  ::Shell_NotifyIconW(NIM_MODIFY, &data);
  ::DestroyIcon(icon_);
  icon_ = fresh;
}

bool Tray::Notify(const Notification& notification) {
  if (!locked_ || (!hide_text_ && !notification.sensitive)) {
    return Show(notification, !notification.silent);
  }
  hidden_.push_back(notification);
  Notification blank = notification;
  blank.body = L"Unlock this computer to read it.";
  blank.can_read = blank.has_link = false;
  return Show(blank, !notification.silent);
}

void Tray::Remove(int id) {
  hidden_.erase(std::remove_if(hidden_.begin(), hidden_.end(),
                               [id](const auto& n) { return n.id == id; }),
                hidden_.end());
  try {
    winrt::Windows::UI::Notifications::ToastNotificationManager::History()
        .Remove(winrt::to_hstring(id), L"reminders", kAppId);
  } catch (const winrt::hresult_error&) {
    // It was gone already.
  }
}

void Tray::ClearRead(const std::set<int>& keep, int through) {
  // 0 is the test.
  auto is_read = [&](int id) {
    return id > 0 && id <= through && keep.count(id) == 0;
  };
  std::vector<int> read;
  for (const auto& n : hidden_) {
    if (is_read(n.id)) read.push_back(n.id);
  }
  try {
    for (const auto& toast :
         winrt::Windows::UI::Notifications::ToastNotificationManager::History()
             .GetHistory(kAppId)) {
      const int id = ::_wtoi(toast.Tag().c_str());
      if (toast.Group() == L"reminders" && is_read(id)) read.push_back(id);
    }
  } catch (const winrt::hresult_error&) {
    // Windows keeps no history for the app, such as when its toasts are off.
  }
  for (const int id : read) Remove(id);
}

std::optional<Tray::Button> Tray::ParseButton(
    const std::wstring& command_line) {
  for (const bool open_link : {false, true}) {
    const std::wstring start =
        std::wstring(kAppId) + (open_link ? kOpenLink : kReadLink);
    const size_t at = command_line.find(start);
    if (at == std::wstring::npos) continue;
    const int id = ::_wtoi(command_line.c_str() + at + start.size());
    if (id > 0) return Button{open_link, id};
  }
  return std::nullopt;
}

bool Tray::Show(const Notification& notification, bool sound) {
  if (ShowToast(notification, sound)) return true;
  // The dot has to do, as the old kind always pops up.
  if (notification.silent) return true;
  // The old kind, which can only be clicked until it disappears.
  NOTIFYICONDATAW data = {sizeof(data)};
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_USER;
  Fill(data.szInfoTitle, notification.title);
  Fill(data.szInfo, notification.body);
  return ::Shell_NotifyIconW(NIM_MODIFY, &data);
}

Tray::Action Tray::ShowMenu(int x, int y) {
  HMENU menu = ::CreatePopupMenu();
  bool startup = StartsWithWindows();
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open");
  ::AppendMenuW(menu, MF_STRING | (startup ? MF_CHECKED : 0u), kMenuStartup,
                L"Start with Windows");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");
  ::SetMenuDefaultItem(menu, kMenuOpen, FALSE);
  // Without this, the menu stays open after a click elsewhere.
  ::SetForegroundWindow(window_);
  int chosen = ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, x, y, 0,
                                window_, nullptr);
  ::DestroyMenu(menu);
  if (chosen == kMenuStartup) SetStartsWithWindows(!startup);
  return chosen == kMenuOpen   ? Action::kOpen
         : chosen == kMenuQuit ? Action::kQuit
                               : Action::kNone;
}

std::optional<Tray::Action> Tray::Handle(UINT message, WPARAM wparam,
                                         LPARAM lparam) {
  if (message == taskbar_created_) {
    // Explorer was restarted and forgot the icon.
    Add();
    return Action::kNone;
  }
  if (message == WM_WTSSESSION_CHANGE) {
    if (wparam == WTS_SESSION_LOCK) locked_ = true;
    if (wparam == WTS_SESSION_UNLOCK) {
      locked_ = false;
      for (const auto& n : hidden_) Show(n, false);
      hidden_.clear();
    }
    return Action::kNone;
  }
  if (message != kTrayMessage) return std::nullopt;
  switch (LOWORD(lparam)) {
    case NIN_SELECT:
    case NIN_KEYSELECT:
    case NIN_BALLOONUSERCLICK:
      return Action::kOpen;
    case WM_CONTEXTMENU:
      return ShowMenu(GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam));
  }
  return Action::kNone;
}

std::optional<std::string> LoadSecret(const wchar_t* name) {
  std::ifstream file(SecretPath(name), std::ios::binary);
  if (!file) return std::nullopt;
  std::string bytes((std::istreambuf_iterator<char>(file)), {});
  DATA_BLOB in = {static_cast<DWORD>(bytes.size()),
                  reinterpret_cast<BYTE*>(bytes.data())};
  DATA_BLOB out = {};
  if (!::CryptUnprotectData(&in, nullptr, nullptr, nullptr, nullptr,
                            CRYPTPROTECT_UI_FORBIDDEN, &out)) {
    return std::nullopt;
  }
  std::string text(reinterpret_cast<char*>(out.pbData), out.cbData);
  ::SecureZeroMemory(out.pbData, out.cbData);
  ::LocalFree(out.pbData);
  return text;
}

bool SaveSecret(const wchar_t* name, const std::string& text) {
  DATA_BLOB in = {static_cast<DWORD>(text.size()),
                  reinterpret_cast<BYTE*>(const_cast<char*>(text.data()))};
  DATA_BLOB out = {};
  if (!::CryptProtectData(&in, L"Reminders", nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &out)) {
    return false;
  }
  std::filesystem::path path = SecretPath(name), part = path;
  part += L".new";
  std::error_code error;
  std::filesystem::create_directories(path.parent_path(), error);
  bool ok;
  {
    std::ofstream file(part, std::ios::binary);
    file.write(reinterpret_cast<char*>(out.pbData), out.cbData);
    file.close();
    ok = !file.fail();
  }
  ::LocalFree(out.pbData);
  return ok && ::MoveFileExW(part.c_str(), path.c_str(),
                             MOVEFILE_REPLACE_EXISTING);
}

void DeleteSecret(const wchar_t* name) {
  std::error_code error;
  std::filesystem::remove(SecretPath(name), error);
}
