import Cocoa
import FlutterMacOS
import UserNotifications

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    contentViewController = flutterViewController
    title = "Reminders"
    appearance = NSAppearance(named: .darkAqua)
    contentMinSize = NSSize(width: 380, height: 480)
    setContentSize(NSSize(width: 820, height: 720))
    center()
    // Closing only hides it; AppDelegate shows it again.
    isReleasedWhenClosed = false

    RegisterGeneratedPlugins(registry: flutterViewController)
    setUpChannel(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

  private func setUpChannel(_ messenger: FlutterBinaryMessenger) {
    let center = UNUserNotificationCenter.current()
    FlutterMethodChannel(name: "reminders/native", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        // Kept in the app's sandbox, which other apps can't read without asking.
        case "load": result(UserDefaults.standard.string(forKey: "store"))
        case "save":
          UserDefaults.standard.set(call.arguments as? String, forKey: "store")
          result(nil)
        case "askPermission":
          center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            DispatchQueue.main.async { result(allowed) }
          }
        case "notify":
          let args = call.arguments as? [String: Any]
          let content = UNMutableNotificationContent()
          content.title = args?["title"] as? String ?? ""
          content.body = args?["body"] as? String ?? ""
          content.sound = .default
          let id = "reminder-\(args?["id"] as? Int ?? 0)"
          center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) {
            error in
            DispatchQueue.main.async {
              result(
                error.map {
                  FlutterError(code: "notify", message: $0.localizedDescription, details: nil)
                })
            }
          }
        default: result(FlutterMethodNotImplemented)
        }
      }
  }
}
