# Development

## Where things are

| `server/src` | |
|---|---|
| `index.ts` | Start, and all routes |
| `scheduler.ts` | When reminders are due |
| `push.ts` | Firebase and Web Push |
| `events.ts` | Live connections |
| `auth.ts` | Accounts, logins, invites |
| `vault.ts` | Encryption with `DATA_KEY` |
| `invite.ts`, `delete-user.ts` | Commands |

| `client` | |
|---|---|
| `lib/app_model.dart` | State, connection, encryption of messages |
| `lib/api.dart` | Requests to the server |
| `lib/times.dart` | Reads times such as `tomorrow 9am` or `Friday at 2pm` |
| `lib/updater.dart`, `lib/zip.dart` | Updates from GitHub releases |
| `lib/links.dart` | Finds links in messages |
| `lib/ui` | Screens |
| `lib/native.dart` | What each platform does itself; see the next rows |
| `windows/runner` | `crypto.cpp`, `tray.cpp`, `pinned_icons.cpp`, `flutter_window.cpp` |
| `android/app/src/main/kotlin` | `Crypto.kt`, `PushService.kt`, `ReminderActivity.kt`, `App.kt`, `LauncherIcon.kt`, `Installer.kt`, `NotificationActions.kt`, `Links.kt` |
| `macos/Runner` | `MainFlutterWindow.swift`, `AppDelegate.swift`, `SelfUpdate.swift` |
| `macos/Installer` | Replaces the app during an update |
| `web` | `crypto.js`, `native.js`, `push.js` |

## Run it locally

Optional, and only for trying changes. Uses its own database, not the real one:

```powershell
docker compose up -d --build
```
```powershell
docker compose exec server npm run invite
```
```powershell
cd client; flutter run -d windows; cd ..
```

The server's address is `localhost:4000`. Run the first command again after changing
the server. For the website at http://localhost:4000, first run
`flutter build web --release --no-web-resources-cdn` in `client`.

`docker compose down -v` stops it and deletes the local database.

## Tests

```powershell
docker compose run --rm --build test
```
```powershell
cd client; flutter analyze; flutter test; cd ..
```

Encryption exists once per platform, and all have to give the same results. After
changing any, run this for each. It logs the installed app out:

```powershell
cd client; flutter run -d <device> -t tool/check_crypto.dart; cd ..
```

It has to print `CRYPTO OK`.

## Packages

Versions are exact, and must be at least 14 days old. After changing any:

```powershell
node check-package-ages.mjs
```

This covers npm and Dart. The one Android library is in
`client/android/app/build.gradle.kts`; check its date by hand.

To add an npm package without installing it on this computer, in `server`:

```powershell
npm install --package-lock-only --before=<date two weeks ago> <package>
```

npm packages can't run scripts while being installed (`server/.npmrc`).

## Publish the image without GitHub

With Docker Desktop signed in to Docker Hub:

```powershell
cd client; flutter build web --release --no-web-resources-cdn; cd ..
```
```powershell
docker buildx create --use
```
```powershell
docker buildx build --platform linux/amd64,linux/arm64 -f server/Dockerfile --target server -t mikeyaworski/reminders:latest --push .
```

The second command is only needed once.

## Releases

GitHub builds all apps and publishes them once `master` has a new version number. The
installed apps then [offer the update](4-apps.md#updates).

1. Once, make a signing key for Android, and never lose it. One from another app of
   yours also works:

   ```powershell
   keytool -genkeypair -keystore release.jks -alias release -keyalg RSA -keysize 4096 -validity 10000
   ```

   Add it to the repository's secrets on GitHub: `ANDROID_KEY`, the file as Base64,
   and `ANDROID_KEY_PASSWORD`. Keep the file outside of this folder. Until both exist,
   the **Apps** workflow fails at "Check the Android key".

2. For each release, set the version in `client/pubspec.yaml`, raise the number after
   the `+`, and set the same version in `client/lib/version.dart`.
3. Push to `master`.

To try an update without a release, build with
`--dart-define=UPDATE_FEED=http://127.0.0.1:<port>/latest`, and serve JSON like
GitHub's there.

## Icons

`python tool/make_icons.py` in `client` draws them all. Android 8 and later use the
ones in `res/drawable` instead, which have to match.
