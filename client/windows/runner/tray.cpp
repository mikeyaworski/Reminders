#include "tray.h"

#include <dpapi.h>
#include <shlobj.h>
#include <windowsx.h>

#include <filesystem>
#include <fstream>
#include <iterator>

#include "resource.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kIconId = 1;
enum : UINT { kMenuOpen = 1, kMenuStartup, kMenuQuit };

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunName[] = L"Reminders";

// Starts without showing the window.
std::wstring StartupCommand() {
  wchar_t path[MAX_PATH] = {};
  ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  return L"\"" + std::wstring(path) + L"\" --hidden";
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

HICON LoadTrayIcon(int id) {
  return static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(id), IMAGE_ICON,
      ::GetSystemMetrics(SM_CXSMICON), ::GetSystemMetrics(SM_CYSMICON), 0));
}

}  // namespace

Tray::Tray(HWND window)
    : window_(window),
      icon_(LoadTrayIcon(IDI_APP_ICON)),
      taskbar_created_(::RegisterWindowMessageW(L"TaskbarCreated")) {
  Add();
}

Tray::~Tray() {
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
  HICON fresh = LoadTrayIcon(id);
  if (!fresh) return;
  NOTIFYICONDATAW data = {sizeof(data)};
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = NIF_ICON;
  data.hIcon = fresh;
  ::Shell_NotifyIconW(NIM_MODIFY, &data);
  ::DestroyIcon(icon_);
  icon_ = fresh;
}

bool Tray::Notify(const std::wstring& title, const std::wstring& body) {
  NOTIFYICONDATAW data = {sizeof(data)};
  data.hWnd = window_;
  data.uID = kIconId;
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_USER;
  Fill(data.szInfoTitle, title);
  Fill(data.szInfo, body);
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
