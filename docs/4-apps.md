# 4. Install the apps

Build these on your computer, which needs [Flutter](https://docs.flutter.dev/install)
3.50 or later. Each app asks for the server's address once, such as `reminders.example.com`.

## Windows

Building also needs the Visual Studio 2022 C++ build tools.

1. Build and install. Quit the app in the tray first when updating:

   ```powershell
   cd client; flutter build windows --release; cd ..
   ```
   ```powershell
   robocopy client\build\windows\x64\runner\Release "$env:LOCALAPPDATA\Programs\Reminders" /MIR
   ```

2. Open `reminders.exe` in `%LOCALAPPDATA%\Programs\Reminders` and log in.
3. Right-click the tray icon and turn on **Start with Windows**.

Closing the window keeps it running in the tray, which notifications need.
For another PC, copy that whole folder.

## Android

Needs Android 8 or later.

1. Build:

   ```powershell
   cd client; flutter build apk --release --target-platform android-arm64; cd ..
   ```

2. Send `client\build\app\outputs\flutter-apk\app-release.apk` to the phone and open
   it there. Allow installing from that source.
3. Log in and allow notifications.

Always build it on the same computer. Android refuses updates signed by another one.
To avoid that, see [Releases](development.md#releases).

## macOS

Needs macOS 13 or later for **Start at Login**. Without a Mac with Xcode, GitHub can
build it:

1. In the repository on GitHub, open **Actions > Apps > Run workflow**.
2. Download `macos` from the finished run, unpack it, open `reminders.dmg` and drag
   the app to Applications.
3. Open it. macOS refuses, as the app isn't notarized: choose **Open Anyway** under
   System Settings > Privacy & Security.
4. Log in, allow notifications, and turn on **Start at Login** in the menu bar icon.

With a Mac: `flutter build macos --release` in `client`. The app is then in
`build/macos/Build/Products/Release`.

## iPad, iPhone and browsers

Open the address and log in. On an iPad or iPhone, use Safari, choose
**Share > Add to Home Screen** and open it from there; notifications only work that
way. Then choose **Turn on** in the bar at the top.

**Check**, on each device: create a reminder for `1 minute`, close the window or app,
and wait for the notification.

Done. See also [Accounts](accounts.md) and [Maintenance](maintenance.md).
