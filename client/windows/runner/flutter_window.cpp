#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring ToWide(const std::string& s) {
  int size = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                   static_cast<int>(s.size()), nullptr, 0);
  std::wstring out(size, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        out.data(), size);
  return out;
}

std::wstring GetText(const flutter::EncodableValue* args, const char* key) {
  const auto* map = std::get_if<flutter::EncodableMap>(args);
  if (!map) return L"";
  auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) return L"";
  const auto* text = std::get_if<std::string>(&it->second);
  return text ? ToWide(*text) : L"";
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
      auto text = LoadStore();
      result->Success(text ? flutter::EncodableValue(*text)
                           : flutter::EncodableValue());
    } else if (method == "save") {
      const auto* text = std::get_if<std::string>(call.arguments());
      if (text && SaveStore(*text)) {
        result->Success();
      } else {
        result->Error("save", "The login could not be saved.");
      }
    } else if (method == "askPermission") {
      result->Success(flutter::EncodableValue(true));
    } else if (method == "notify") {
      if (tray_->Notify(GetText(call.arguments(), "title"),
                        GetText(call.arguments(), "body"))) {
        result->Success();
      } else {
        result->Error("notify", "Windows refused the notification.");
      }
    } else {
      result->NotImplemented();
    }
  });
}

UINT FlutterWindow::ShowMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"RemindersShow");
  return message;
}

void FlutterWindow::BringToFront() {
  hidden_ = false;
  ::ShowWindow(GetHandle(), ::IsIconic(GetHandle()) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(GetHandle());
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
      return 0;
    }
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
