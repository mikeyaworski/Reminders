# Reminders

Reminders for Windows, macOS, Android and the web. A server keeps them, and
notifies every device when one is due.

- `server` – Node and Postgres. The scheduler is the one from Utility-Discord-Bot.
- `client` – the Flutter app, for all platforms.

## Running it locally

Needs Docker. The server, its packages and the database only exist in containers,
which see none of this computer's files.

    cp server/.env.example server/.env
    docker compose up -d --build

Create a user, or change a password. This also works for more users later:

    docker compose run --rm server npm run set-password -- <username>

The server is then at http://localhost:4000, for this computer only.

## The app

Needs [Flutter](https://docs.flutter.dev/install) 3.50 or later. In `client`:

    flutter build windows --release
    flutter build apk --release --target-platform android-arm64
    flutter build macos --release
    flutter build web --release --no-web-resources-cdn

- **Windows** also needs the Visual Studio 2022 C++ build tools. The result is the
  whole folder `build/windows/x64/runner/Release`.
- **macOS** has to be built on a Mac with Xcode, or by GitHub.
- **Web** is copied into the server's image, so run
  `docker compose up -d --build` afterwards and open the server's address.
- **iPad**: open the website in Safari, add it to the Home Screen, and open it from
  there. It can then get notifications.

## How notifications arrive

| | |
|---|---|
| Windows, macOS | The app stays connected from the tray or menu bar, also with its window closed. "Start with Windows" or "Start at Login" is in that icon's menu. After quitting, missed reminders are shown at the next start. |
| Android | Through Firebase, also while the app is closed. |
| Web | Through the browser's push service, also while the page is closed. Needs HTTPS, except on localhost. |

### Firebase, for Android

1. Create a project at https://console.firebase.google.com. Analytics isn't needed.
2. Add an Android app with the package name `com.remindersapp.reminders` and
   download `google-services.json`. Skip the other steps.
3. Under Project settings > Service accounts, generate a new private key. This file
   is a secret.
4. Put both into `server/.env` as Base64. This PowerShell command copies a file that
   way:

       [Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\google-services.json")) | Set-Clipboard

5. Run `docker compose up -d` again, and open the app once on each phone.

The message of a reminder passes through Google this way. Browsers get theirs
encrypted.

## Production

This uses what Utility-Discord-Bot already has: its VM, its Cloudflare tunnel and
its Supabase project. The tables are made at the first start in their own schema
`reminders_app`, which Supabase's public API doesn't show.

On the computer with this folder, copy `server/.env.example` to `server/.env.prod`
and fill in `DATABASE_URL`, `DATABASE_CA`, `TRUST_PROXY=1` and the Firebase values.
Then, for the first time and for every update, in PowerShell:

    cd client; flutter build web --release --no-web-resources-cdn; cd ..
    tar --exclude "server/.env*" -czf reminders.tgz docker-compose.prod.yml docker-compose.tunnel.yml server client/build/web
    scp reminders.tgz <user>@<vm>:reminders.tgz
    scp server/.env.prod <user>@<vm>:reminders.env

On the VM:

    mkdir -p reminders && tar -xzf reminders.tgz -C reminders && mv reminders.env reminders/server/.env
    chmod 600 reminders/server/.env && cd reminders
    docker compose -f docker-compose.prod.yml -f docker-compose.tunnel.yml up -d --build

For the first time, also create your user:

    docker compose -f docker-compose.prod.yml run --rm server npm run set-password -- <username>

The same command adds more people, each with their own reminders, and resets passwords.

In Cloudflare, add a route to the tunnel with the service `http://reminders:4000`.

Without the tunnel, leave out `docker-compose.tunnel.yml`. The server listens on
`127.0.0.1:4000`, for any reverse proxy with HTTPS, such as Caddy or
`tailscale serve --bg 4000`. The apps refuse plain HTTP outside of private networks.

Run only one copy of the server, or every reminder is sent twice.

## Packages

Versions are exact, and none may be newer than 14 days. After changing any, run:

    node check-package-ages.mjs

It covers the npm and Dart packages. The one Android library is pinned in
`client/android/app/build.gradle.kts`; check its date by hand. To add an npm
package without installing it on this computer, in `server`:

    npm install --package-lock-only --before=<date two weeks ago> <package>

npm packages can't run scripts while being installed (`server/.npmrc`).

## Tests

    docker compose run --rm --build test
    cd client && flutter test

## Releases

Set the version in `client/pubspec.yaml`, then push a tag such as `v1.0.0`. GitHub
builds all apps and publishes them. It needs the secrets `ANDROID_KEY`, a keystore
as Base64 with the key under the alias `release`, and `ANDROID_KEY_PASSWORD`.
Android only installs updates with the same signature, so never lose that key.
The Mac app isn't notarized: allow it once under System Settings > Privacy &
Security.
