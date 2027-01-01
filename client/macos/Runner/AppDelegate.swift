import Cocoa
import FlutterMacOS
import ServiceManagement
import UserNotifications

/// Keeps the app in the menu bar without a window, and shows notifications.
@main
class AppDelegate: FlutterAppDelegate, UNUserNotificationCenterDelegate, NSMenuDelegate {
  private var statusItem: NSStatusItem?
  private var startAtLogin: NSMenuItem?
  private var activity: NSObjectProtocol?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Without a call to super: FlutterAppDelegate lacks this method, and the
    // exception would skip everything below.
    UNUserNotificationCenter.current().delegate = self
    // Otherwise macOS slows the app down while its window is closed.
    activity = ProcessInfo.processInfo.beginActivity(
      options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for reminders")

    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    menu.delegate = self
    menu.addItem(withTitle: "Open Reminders", action: #selector(open), keyEquivalent: "").target = self
    if #available(macOS 13.0, *) {
      startAtLogin = menu.addItem(
        withTitle: "Start at Login", action: #selector(toggleStartAtLogin), keyEquivalent: "")
      startAtLogin?.target = self
    }
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    item.menu = menu
    statusItem = item
    showUnread(false)
  }

  /// Whether the bell in the menu bar has a dot.
  func showUnread(_ on: Bool) {
    statusItem?.button?.image = NSImage(
      systemSymbolName: on ? "bell.badge.fill" : "bell.fill",
      accessibilityDescription: on ? "Reminders, with a new one" : "Reminders")
  }

  override func applicationDidBecomeActive(_ notification: Notification) {
    (mainFlutterWindow as? MainFlutterWindow)?.opened()
  }

  func menuWillOpen(_ menu: NSMenu) {
    if #available(macOS 13.0, *) {
      startAtLogin?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
  }

  @objc private func toggleStartAtLogin() {
    guard #available(macOS 13.0, *) else { return }
    do {
      if SMAppService.mainApp.status == .enabled {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
    } catch {
      NSAlert(error: error).runModal()
    }
  }

  @objc func open() {
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows: Bool
  ) -> Bool {
    if !hasVisibleWindows { open() }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // Also show notifications while the app is in front.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let silent = notification.request.content.interruptionLevel == .passive
    completionHandler(silent ? [.list] : [.banner, .list, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    DispatchQueue.main.async { self.open() }
    completionHandler()
  }
}

/// Shows notifications, without their text while the screen is locked if they are
/// sensitive or the user wants that for all.
final class Notifier {
  static let shared = Notifier()
  var hidesText = false
  private var sawLock = false
  /// Came while the screen was locked, and are shown in full afterwards.
  private var hidden: [(id: Int, title: String, body: String, silent: Bool)] = []

  private init() {
    let center = DistributedNotificationCenter.default()
    center.addObserver(
      forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
    ) { [weak self] _ in self?.sawLock = true }
    center.addObserver(
      forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
    ) { [weak self] _ in self?.unlocked() }
  }

  var isLocked: Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return sawLock || session?["CGSSessionScreenIsLocked"] as? Bool == true
  }

  private func unlocked() {
    sawLock = false
    let all = hidden
    hidden = []
    for n in all { add(n.id, n.title, n.body, sound: nil, silent: n.silent) { _ in } }
    NSApp.windows.lazy.compactMap { $0 as? MainFlutterWindow }.first?.opened()
  }

  /// Calls back with what went wrong, if anything.
  func show(
    _ id: Int, title: String, body: String, sensitive: Bool, silent: Bool,
    _ done: @escaping (String?) -> Void
  ) {
    let hide = (hidesText || sensitive) && isLocked
    if hide { hidden.append((id, title, body, silent)) }
    add(
      id, title, hide ? "Unlock this Mac to read it." : body, sound: silent ? nil : .default,
      silent: silent
    ) { problem in
      // The app then shows the reminder in its window, which may be closed.
      if problem != nil {
        NSApp.windows.first { $0 is MainFlutterWindow }?.orderFrontRegardless()
        NSApp.requestUserAttention(.criticalRequest)
      }
      done(problem)
    }
  }

  /// Takes away the notifications up to `through`, apart from the ones in `keep`.
  func clearRead(keep: Set<Int>, through: Int) {
    func isRead(_ id: Int) -> Bool { id > 0 && id <= through && !keep.contains(id) }
    hidden.removeAll { isRead($0.id) }
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { all in
      // Tests have other names.
      let read = all.map(\.request.identifier).filter { name in
        name.hasPrefix("reminder-") && Int(name.dropFirst("reminder-".count)).map(isRead) == true
      }
      if !read.isEmpty { center.removeDeliveredNotifications(withIdentifiers: read) }
    }
  }

  private func add(
    _ id: Int, _ title: String, _ body: String, sound: UNNotificationSound?, silent: Bool,
    _ done: @escaping (String?) -> Void
  ) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = sound
    // Only goes to the notification center.
    if silent { content.interruptionLevel = .passive }
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized
        || settings.authorizationStatus == .provisional
      else {
        DispatchQueue.main.async { done("Notifications are off in the system settings.") }
        return
      }
      // Takes the place of an earlier one with the same name, maybe without a
      // banner, so each test (0) gets its own.
      let name = id == 0 ? UUID().uuidString : "reminder-\(id)"
      center.add(
        UNNotificationRequest(identifier: name, content: content, trigger: nil)
      ) { error in
        DispatchQueue.main.async { done(error?.localizedDescription) }
      }
    }
  }
}
