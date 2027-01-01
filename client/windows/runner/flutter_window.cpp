#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "crypto.h"
#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

std::wstring ToWide(const std::string& s) {
  int size = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                   static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(size, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        out.data(), size);
  return out;
}

// The text in |args|, or the one named |key| if that is a map.
std::string GetText(const flutter::EncodableValue* args,
                    const char* key = nullptr) {
  if (const auto* map = std::get_if<flutter::EncodableMap>(args)) {
    auto it = map->find(flutter::EncodableValue(key ? key : ""));
    args = it == map->end() ? nullptr : &it->second;
  }
  const auto* text = args ? std::get_if<std::string>(args) : nullptr;
  return text ? *text : "";
}

int GetInt(const flutter::EncodableValue* args, const char* key) {
  if (const auto* map = std::get_if<flutter::EncodableMap>(args)) {
    auto it = map->find(flutter::EncodableValue(key));
    if (it != map->end()) {
      if (const auto* n = std::get_if<int32_t>(&it->second)) return *n;
    }
  }
  return 0;
}

std::set<int> GetInts(const flutter::EncodableValue* args, const char* key) {
  std::set<int> ints;
  if (const auto* map = std::get_if<flutter::EncodableMap>(args)) {
    auto it = map->find(flutter::EncodableValue(key));
    if (it != map->end()) {
      if (const auto* list =
              std::get_if<flutter::EncodableList>(&it->second)) {
        for (const auto& value : *list) {
          if (const auto* n = std::get_if<int32_t>(&value)) ints.insert(*n);
        }
      }
    }
  }
  return ints;
}

bool GetBool(const flutter::EncodableValue* args, const char* key) {
  if (const auto* map = std::get_if<flutter::EncodableMap>(args)) {
    auto it = map->find(flutter::EncodableValue(key));
    if (it != map->end()) {
      if (const auto* on = std::get_if<bool>(&it->second)) return *on;
    }
  }
  return false;
}

// Ends the app; the tray uses WM_APP + 1.
constexpr UINT kQuitMessage = WM_APP + 2;
// The user may have opened the window.
constexpr UINT kOpenedMessage = WM_APP + 3;

constexpr wchar_t kLoginFile[] = L"login.dat", kKeyFile[] = L"key.dat";

using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

void Reply(Result& result, const std::optional<std::string>& text) {
  if (text) {
    result->Success(flutter::EncodableValue(*text));
  } else {
    result->Error("crypto", "Encrypting or decrypting failed.");
  }
}

// Returns false if |method| is about something else.
bool HandleCrypto(const std::string& method,
                  const flutter::EncodableValue* args, Result& result) {
  if (method == "derive") {
    auto keys =
        crypto::Derive(GetText(args, "username"), GetText(args, "password"));
    if (keys) {
      result->Success(flutter::EncodableValue(flutter::EncodableMap{
          {flutter::EncodableValue("login"),
           flutter::EncodableValue(keys->login)},
          {flutter::EncodableValue("wrap"),
           flutter::EncodableValue(keys->wrap)},
      }));
    } else {
      Reply(result, std::nullopt);
    }
  } else if (method == "newWrappedKey") {
    auto key = crypto::NewKey();
    Reply(result, key ? crypto::Wrap(GetText(args), *key) : std::nullopt);
  } else if (method == "rewrap") {
    auto key =
        crypto::Unwrap(GetText(args, "oldKey"), GetText(args, "wrapped"));
    Reply(result,
          key ? crypto::Wrap(GetText(args, "newKey"), *key) : std::nullopt);
  } else if (method == "unlock") {
    auto key =
        crypto::Unwrap(GetText(args, "wrapKey"), GetText(args, "wrapped"));
    if (key && SaveSecret(kKeyFile, *key)) {
      result->Success();
    } else {
      Reply(result, std::nullopt);
    }
  } else if (method == "forget") {
    DeleteSecret(kKeyFile);
    result->Success();
  } else if (method == "hasKey") {
    result->Success(flutter::EncodableValue(LoadSecret(kKeyFile).has_value()));
  } else if (method == "seal") {
    auto key = LoadSecret(kKeyFile);
    Reply(result, key ? crypto::Seal(*key, GetText(args)) : std::nullopt);
  } else if (method == "open") {
    auto key = LoadSecret(kKeyFile);
    flutter::EncodableList texts;
    if (const auto* list = std::get_if<flutter::EncodableList>(args)) {
      for (const auto& sealed : *list) {
        auto text = key ? crypto::Open(*key, GetText(&sealed)) : std::nullopt;
        texts.push_back(text ? flutter::EncodableValue(*text)
                             : flutter::EncodableValue());
      }
    }
    result->Success(flutter::EncodableValue(texts));
  } else {
    return false;
  }
  return true;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool hidden)
    : project_(project), hidden_(hidden) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetUpChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!hidden_) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetUpChannel() {
  tray_ = std::make_unique<Tray>(GetHandle());
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "reminders/native",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "load") {
      auto text = LoadSecret(kLoginFile);
      result->Success(text ? flutter::EncodableValue(*text)
                           : flutter::EncodableValue());
      // The Dart side listens by now.
      if (start_button_) HandleButton(*start_button_);
      start_button_.reset();
    } else if (method == "save") {
      const auto* text = std::get_if<std::string>(call.arguments());
      if (text && SaveSecret(kLoginFile, *text)) {
        result->Success();
      } else {
        result->Error("save", "The login could not be saved.");
      }
    } else if (method == "askPermission") {
      result->Success(flutter::EncodableValue(true));
    } else if (method == "notify") {
      if (tray_->Notify({GetInt(call.arguments(), "id"),
                         ToWide(GetText(call.arguments(), "title")),
                         ToWide(GetText(call.arguments(), "body")),
                         GetBool(call.arguments(), "sensitive"),
                         GetBool(call.arguments(), "silent"),
                         GetBool(call.arguments(), "canRead"),
                         GetBool(call.arguments(), "hasLink")})) {
        result->Success();
      } else {
        result->Error("notify", "Windows refused the notification.");
      }
    } else if (method == "clearRead") {
      tray_->ClearRead(GetInts(call.arguments(), "keep"),
                       GetInt(call.arguments(), "through"));
      result->Success();
    } else if (method == "isOpen") {
      result->Success(flutter::EncodableValue(IsOpen()));
    } else if (method == "showUnread") {
      const auto* on = std::get_if<bool>(call.arguments());
      tray_->SetUnread(on && *on);
      result->Success();
    } else if (method == "hideText") {
      const auto* on = std::get_if<bool>(call.arguments());
      tray_->SetHideText(on && *on);
      result->Success();
    } else if (method == "notificationSettings") {
      ::ShellExecuteW(GetHandle(), L"open", L"ms-settings:notifications",
                      nullptr, nullptr, SW_SHOWNORMAL);
      result->Success();
    } else if (method == "openLink") {
      const std::wstring link = ToWide(GetText(call.arguments()));
      // "open" could also run a program, so accept nothing but web pages.
      const bool web =
          link.rfind(L"https://", 0) == 0 || link.rfind(L"http://", 0) == 0;
      result->Success(flutter::EncodableValue(
          web && reinterpret_cast<INT_PTR>(
                     ::ShellExecuteW(GetHandle(), L"open", link.c_str(),
                                     nullptr, nullptr, SW_SHOWNORMAL)) > 32));
    } else if (method == "showIcon") {
      ShowIcon(GetText(call.arguments()));
      result->Success();
    } else if (method == "refreshIcons") {
      PinnedIcons::ForgetCached();
      result->Success();
    } else if (method == "restart") {
      result->Success(flutter::EncodableValue(Restart()));
    } else if (!HandleCrypto(method, call.arguments(), result)) {
      result->NotImplemented();
    }
  });
}

void FlutterWindow::ShowIcon(const std::string& color) {
  const int id = color == "purple"  ? IDI_PURPLE_ICON
                 : color == "green" ? IDI_GREEN_ICON
                 : color == "red"   ? IDI_RED_ICON
                                    : IDI_APP_ICON;
  const UINT dpi = ::GetDpiForWindow(GetHandle());
  auto show = [&](WPARAM kind, int metric, HICON& icon) {
    const int size = ::GetSystemMetricsForDpi(metric, dpi);
    auto fresh = static_cast<HICON>(
        ::LoadImageW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(id),
                     IMAGE_ICON, size, size, LR_DEFAULTCOLOR));
    if (!fresh) return;
    ::SendMessageW(GetHandle(), WM_SETICON, kind,
                   reinterpret_cast<LPARAM>(fresh));
    if (icon) ::DestroyIcon(icon);
    icon = fresh;
  };
  show(ICON_BIG, SM_CXICON, big_icon_);
  show(ICON_SMALL, SM_CXSMICON, small_icon_);
  tray_->SetIcon(id);
  pinned_icons_.Show(id);
}

bool FlutterWindow::Restart() {
  // An update renamed this program, and put the new one under its old name.
  wchar_t path[MAX_PATH] = {};
  ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  std::wstring command = L"\"" + std::wstring(path) + L"\" --restarted";
  STARTUPINFOW startup = {sizeof(startup)};
  PROCESS_INFORMATION process = {};
  if (!::CreateProcessW(path, command.data(), nullptr, nullptr, FALSE, 0,
                        nullptr, nullptr, &startup, &process)) {
    return false;
  }
  // Lets it come to the front once it has a window.
  ::AllowSetForegroundWindow(process.dwProcessId);
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  ::PostMessageW(GetHandle(), kQuitMessage, 0, 0);
  return true;
}

UINT FlutterWindow::ShowMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"RemindersShow");
  return message;
}

UINT FlutterWindow::ButtonMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"RemindersButton");
  return message;
}

void FlutterWindow::HandleButton(const Tray::Button& button) {
  if (!channel_ || !tray_) return;
  tray_->Remove(button.id);
  channel_->InvokeMethod(
      button.open_link ? "openedLink" : "read",
      std::make_unique<flutter::EncodableValue>(button.id));
}

bool FlutterWindow::IsOpen() {
  return !tray_->locked() && ::GetForegroundWindow() == GetHandle() &&
         ::IsWindowVisible(GetHandle()) && !::IsIconic(GetHandle());
}

void FlutterWindow::Opened() {
  if (channel_ && tray_ && IsOpen()) channel_->InvokeMethod("opened", nullptr);
}

void FlutterWindow::BringToFront() {
  hidden_ = false;
  ::ShowWindow(GetHandle(), ::IsIconic(GetHandle()) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(GetHandle());
  Opened();
}

void FlutterWindow::OnDestroy() {
  channel_ = nullptr;
  tray_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (tray_) {
    if (auto action = tray_->Handle(message, wparam, lparam)) {
      if (*action == Tray::Action::kOpen) BringToFront();
      if (*action == Tray::Action::kQuit) ::DestroyWindow(hwnd);
      if (message == WM_WTSSESSION_CHANGE) {
        ::PostMessageW(hwnd, kOpenedMessage, 0, 0);
      }
      return 0;
    }
  }
  if (message == kQuitMessage) {
    ::DestroyWindow(hwnd);
    return 0;
  }
  if (message == kOpenedMessage) {
    Opened();
    return 0;
  }
  if (message == ButtonMessage()) {
    HandleButton({wparam != 0, static_cast<int>(lparam)});
    return 0;
  }
  if (message == ShowMessage()) {
    BringToFront();
    return 0;
  }

  switch (message) {
    case WM_CLOSE:
      // Reminders keep arriving; Quit is in the tray's menu.
      ::ShowWindow(hwnd, SW_HIDE);
      return 0;
    case WM_ACTIVATEAPP:
      // The user may have pinned the app in the meantime.
      if (wparam) {
        pinned_icons_.Refresh();
        // Windows may only bring the window to the front after this.
        ::PostMessageW(hwnd, kOpenedMessage, 0, 0);
      }
      break;
    case WM_SIZE:
      // Opened from the taskbar.
      if (wparam != SIZE_MINIMIZED) {
        ::PostMessageW(hwnd, kOpenedMessage, 0, 0);
      }
      break;
    case WM_GETMINMAXINFO: {
      double scale = ::GetDpiForWindow(hwnd) / 96.0;
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = static_cast<LONG>(380 * scale);
      info->ptMinTrackSize.y = static_cast<LONG>(480 * scale);
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
