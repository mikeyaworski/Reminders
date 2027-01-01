#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "pinned_icons.h"
#include "tray.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|, which
  // stays in the tray at first if |hidden|.
  FlutterWindow(const flutter::DartProject& project, bool hidden);
  virtual ~FlutterWindow();

  // Sent by other copies of the app, to bring this one to the front.
  static UINT ShowMessage();
  // Likewise, for a button of a notification: whether to open the link, and the
  // notification's ID.
  static UINT ButtonMessage();

  // The button that started the app, if any. Call it before Create.
  void StartWith(const Tray::Button& button) { start_button_ = button; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Notifications and the saved login for the Dart side.
  void SetUpChannel();
  void BringToFront();
  // Starts the newer version that is in this one's place, and ends this one.
  bool Restart();
  // Shows the app's icon in an accent color.
  void ShowIcon(const std::string& color);
  PinnedIcons pinned_icons_;
  HICON big_icon_ = nullptr, small_icon_ = nullptr;
  bool hidden_;
  // Whether the user has the window in front of them.
  bool IsOpen();
  // Tells the app that this may have become true.
  void Opened();
  void HandleButton(const Tray::Button& button);
  std::optional<Tray::Button> start_button_;

  std::unique_ptr<Tray> tray_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
