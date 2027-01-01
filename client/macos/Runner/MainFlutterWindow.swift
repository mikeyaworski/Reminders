import Cocoa
import CommonCrypto
import CryptoKit
import FlutterMacOS
import UserNotifications

class MainFlutterWindow: NSWindow {
  private var channel: FlutterMethodChannel?

  /// Whether the user has the window in front of them.
  private var isOpen: Bool { NSApp.isActive && isVisible && !Notifier.shared.isLocked }

  /// Tells the app that the user may have opened the window.
  func opened() {
    if isOpen { channel?.invokeMethod("opened", arguments: nil) }
  }

  override func becomeKey() {
    super.becomeKey()
    opened()
  }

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
    let channel = FlutterMethodChannel(name: "reminders/native", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
        switch call.method {
        // Kept in the app's sandbox, which other apps can't read without asking.
        case "load": result(UserDefaults.standard.string(forKey: "store"))
        case "save":
          UserDefaults.standard.set(call.arguments as? String, forKey: "store")
          result(nil)
        case "askPermission":
          center.requestAuthorization(options: [.alert, .sound]) { allowed, error in
            center.getNotificationSettings { settings in
              DispatchQueue.main.async {
                // Allowed but without banners is as good as off.
                result(
                  error.map {
                    FlutterError(
                      code: "permission", message: $0.localizedDescription, details: nil)
                  } ?? (allowed && settings.alertStyle != .none))
              }
            }
          }
        case "notificationSettings":
          NSWorkspace.shared.open(
            URL(
              string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
                + "?id=\(Bundle.main.bundleIdentifier ?? "")")!)
          result(nil)
        case "isOpen": result(self?.isOpen ?? false)
        case "showUnread":
          (NSApp.delegate as? AppDelegate)?.showUnread(call.arguments as? Bool ?? false)
          result(nil)
        case "hideText":
          Notifier.shared.hidesText = call.arguments as? Bool ?? false
          result(nil)
        case "notify":
          let args = call.arguments as? [String: Any]
          Notifier.shared.show(
            args?["id"] as? Int ?? 0, title: args?["title"] as? String ?? "",
            body: args?["body"] as? String ?? "",
            sensitive: args?["sensitive"] as? Bool ?? false,
            silent: args?["silent"] as? Bool ?? false
          ) { problem in
            result(problem.map { FlutterError(code: "notify", message: $0, details: nil) })
          }
        case "clearRead":
          let args = call.arguments as? [String: Any]
          Notifier.shared.clearRead(
            keep: Set(args?["keep"] as? [Int] ?? []), through: args?["through"] as? Int ?? 0)
          result(nil)
        case "openLink":
          let link = URL(string: call.arguments as? String ?? "")
          let web = link?.scheme == "https" || link?.scheme == "http"
          result(web && NSWorkspace.shared.open(link!))
        case "showIcon":
          // In the Dock, for as long as the app runs. Without a picture, as for
          // blue, it is the app's own icon again.
          NSApp.applicationIconImage = NSImage(named: "Icon-\(call.arguments as? String ?? "")")
          result(nil)
        case "install":
          SelfUpdate.install(call.arguments as? String ?? "") { problem in
            result(problem.map { FlutterError(code: "install", message: $0, details: nil) } ?? true)
          }
        case "restart": SelfUpdate.restart { result($0) }
        default:
          // Deriving keys takes a moment.
          DispatchQueue.global(qos: .userInitiated).async {
            let reply = Self.handleCrypto(call)
            DispatchQueue.main.async { result(reply) }
          }
        }
      }
  }
  private static func handleCrypto(_ call: FlutterMethodCall) -> Any? {
    let args = call.arguments as? [String: String] ?? [:]
    let text = call.arguments as? String ?? ""
    let store = UserDefaults.standard
    let key = store.string(forKey: "messageKey")
    do {
      switch call.method {
      case "derive":
        return try Crypto.derive(username: args["username"] ?? "", password: args["password"] ?? "")
      case "newWrappedKey":
        return try Crypto.encrypt(text, SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
      case "rewrap":
        let messageKey = try Crypto.decrypt(args["oldKey"] ?? "", args["wrapped"] ?? "")
        return try Crypto.encrypt(args["newKey"] ?? "", messageKey)
      case "unlock":
        let messageKey = try Crypto.decrypt(args["wrapKey"] ?? "", args["wrapped"] ?? "")
        store.set(messageKey.base64EncodedString(), forKey: "messageKey")
        return nil
      case "forget":
        store.removeObject(forKey: "messageKey")
        return nil
      case "hasKey": return key != nil
      case "seal": return try Crypto.encrypt(key ?? "", Data(text.utf8))
      case "open":
        return (call.arguments as? [String] ?? []).map { sealed -> Any in
          guard let bytes = try? Crypto.decrypt(key ?? "", sealed) else { return NSNull() }
          return String(decoding: bytes, as: UTF8.self)
        }
      default: return FlutterMethodNotImplemented
      }
    } catch {
      return FlutterError(code: "crypto", message: "\(error)", details: nil)
    }
  }
}

/// The encryption of reminders, with what macOS has built in. Every platform does
/// the same; docs/security.md describes it. Keys and encrypted data are Base64.
private enum Crypto {
  struct Failure: Error {}

  static func derive(username: String, password: String) throws -> [String: String] {
    let salt = Array("reminders:\(username)".utf8)
    var master = [UInt8](repeating: 0, count: 32)
    let status = CCKeyDerivationPBKDF(
      CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, salt, salt.count,
      CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &master, master.count)
    guard status == kCCSuccess else { throw Failure() }
    let key = SymmetricKey(data: master)
    func mac(_ name: String) -> String {
      Data(HMAC<SHA256>.authenticationCode(for: Data(name.utf8), using: key)).base64EncodedString()
    }
    return ["login": mac("login"), "wrap": mac("wrap")]
  }

  private static func decode(_ text: String) throws -> Data {
    guard let data = Data(base64Encoded: text) else { throw Failure() }
    return data
  }

  static func encrypt(_ key: String, _ bytes: Data) throws -> String {
    // Nonce, data and tag in one.
    let sealed = try AES.GCM.seal(bytes, using: SymmetricKey(data: decode(key)))
    guard let all = sealed.combined else { throw Failure() }
    return all.base64EncodedString()
  }

  /// Throws if the key is wrong or the data was changed.
  static func decrypt(_ key: String, _ sealed: String) throws -> Data {
    try AES.GCM.open(AES.GCM.SealedBox(combined: decode(sealed)), using: SymmetricKey(data: decode(key)))
  }
}
