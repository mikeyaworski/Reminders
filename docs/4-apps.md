# 4. Install the apps

Download them from **Releases** in the repository on GitHub. There is no release yet?
See [Releases](development.md#releases), or [build them yourself](#build-them-yourself).

Each app asks for the server's address once, such as `reminders.example.com`.

## Windows

1. Unpack `reminders.zip` into `%LOCALAPPDATA%\Programs`.
2. Open `reminders.exe` in the new `Reminders` folder and log in. If Windows warns
   about an unknown app, choose **More info > Run anyway**.
3. Right-click the tray icon and turn on **Start with Windows**.

Closing the window keeps it running in the tray, which notifications need.

## Android

Needs Android 8 or later.

1. Open `reminders.apk` on the phone. Allow installing from that source.
2. Log in and allow notifications.

Android refuses an APK that was signed elsewhere than the installed one. Uninstall the
app first when changing between a release and one you built yourself.

## macOS

Needs macOS 13 or later for **Start at Login**.

1. Open `reminders.dmg` and drag the app to Applications.
2. Open it. macOS refuses, as the app isn't notarized: choose **Open Anyway** under
   System Settings > Privacy & Security.
3. Log in, allow notifications, and turn on **Start at Login** in the menu bar icon.

## iPad, iPhone and browsers

Open the address and log in. On an iPad or iPhone, use Safari, choose
**Share > Add to Home Screen** and open it from there; notifications only work that
way. Then choose **Turn on** in the bar at the top.

**Check**, on each device: create a reminder for `1 minute`, close the window or app,
and wait for the notification.

## Updates

The apps look for a new release twice a day and then show **Update available**.
Click it for the links to the release and the file. Nothing is downloaded until you
click **Update** there. You stay logged in. Turn this off, or check right away, under
**Account icon > Settings**. The website always is the newest version.

This only works while the repository is public, as the apps can't log in to GitHub.

## Hide text on the lock screen

Tick **Sensitive** for a single reminder, which counts on all devices. Or hide the text
of all reminders under **Account icon > Settings**, for each device on its own. While
the screen is locked, notifications then only say that there is a reminder.

- **Android** may pause the app in the background, and then can't hide a notification
  that came before the screen was locked. Sensitive reminders are then missing from the
  lock screen altogether. For the setting, also hide sensitive content in Android's own
  settings for the lock screen to be sure.
- **Browsers, iPad and iPhone** can't tell when the screen is locked, so their
  notifications never show the text.

## Silent reminders

Tick **Silent** for a reminder that should wait for you without a sound, vibration or
pop-up:

- **Android**: an icon in the status bar, and an entry in the list of notifications.
- **Windows, macOS**: an entry in the notification center, and the
  [dot](#unread-reminders) that all reminders get.
- **Browsers, iPad and iPhone**: no sound where the browser supports that, but there may
  still be a pop-up.

## Unread reminders

The tray icon on Windows and the menu bar icon on macOS have a dot while there are
unread reminders. Opening the app on any device marks new ones as read, on all devices.

Reading or deleting a reminder on one device also takes its notification away on the
others. A sleeping Android phone may take a while. Browsers, iPads and iPhones only do it
while the page is open, as they can't be told without showing another notification.

To keep one for later, choose **Mark as unread** under **Past**. It then stays unread
until you mark it as read or delete it.

On Android and Windows, notifications have a **Mark as read** button, which also works
without internet and tells the server later. If the reminder has exactly one link, there is an
**Open link** button too, which also marks it as read. Notifications with hidden text
have no buttons.

Windows may keep the tray icon behind the **^**; drag it out to see the dot.

## Color

**Account icon > Settings** has four accent colors, for each device on its own. They
also change the app's icon:

- **Windows**: window, tray, and the icons pinned to the taskbar or the Start menu.
  `reminders.exe` itself stays blue.
- **Android**: once you leave the app. Some phones take the icon off the home screen;
  add it again from the list of apps.
- **macOS**: in the Dock, while the app runs.
- **Website**: the icon stays blue.

## Build them yourself

Needs [Flutter](https://docs.flutter.dev/install) 3.50 or later, and for Windows the
Visual Studio 2022 C++ build tools.

| | In `client` | Result |
|---|---|---|
| Windows | `flutter build windows --release` | `build\windows\x64\runner\Release`, the whole folder |
| Android | `flutter build apk --release --target-platform android-arm64` | `build\app\outputs\flutter-apk\app-release.apk` |
| macOS | `flutter build macos --release` | `build/macos/Build/Products/Release` |

Without a Mac or Visual Studio, GitHub can do it: open **Actions > Apps > Run
workflow**, and download the files from the finished run.

Done. See also [Accounts](accounts.md) and [Maintenance](maintenance.md).
