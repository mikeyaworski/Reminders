# Security

## Who can see what

| | Messages | Times | Usernames |
|---|---|---|---|
| You, logged in on your device | yes | yes | yes |
| Someone with a copy of the database | no | no | yes |
| The running server, and whoever controls it | no | yes | yes |
| Cloudflare, which the traffic passes through | no | yes | yes |
| Firebase and browser push services | no | when one is sent | no |

The server also sees whether a reminder is marked as sensitive or silent, and so does
Firebase when one is sent.

A copy of the database also shows how many reminders each person has, which past ones
are unread, when their devices last connected, and push addresses. Those are useless
without the server's Firebase and Web Push keys.

With [Tailscale](tailscale.md) in place of Cloudflare, the traffic is only decrypted on
the Raspberry Pi.

The server has to know the times, as it decides when a reminder is due.

## How it works

Two layers of AES-256-GCM:

1. **Messages, by the device.** Each account has a random key that only its devices
   can read. The server only ever has messages encrypted.
2. **Whole reminders, by the server**, with `DATA_KEY` from its settings. This hides
   the times in the database, and is why the key must not be kept there.

The password never leaves the device:

```
master = PBKDF2-SHA256(password, "reminders:" + username, 600000 rounds)
login  = HMAC(master, "login")   sent to the server, which stores its SHA-256
wrap   = HMAC(master, "wrap")    stays on the device
```

The message key is stored on the server, encrypted with `wrap`. So logging in on a
new device only takes the password, and changing it doesn't touch the reminders. A
wrong password fails at the login; even without that, decryption would fail.

## On your devices

| | The message key and login are in |
|---|---|
| Windows | `%APPDATA%\Reminders`, encrypted for your Windows user |
| Android | The app's private storage, left out of backups |
| macOS | The app's sandbox, not encrypted separately |
| Browsers | A key that scripts can't export, and a cookie they can't read |

Anyone who can use your unlocked device can read your reminders. Logging out removes
the key.

## Other protection

- Accounts need an invite. After 10 wrong tries, an address waits 15 minutes.
- Apps refuse plain HTTP, except in private networks.
- The Raspberry Pi opens no port to the internet; the tunnel connects outwards.
- The container is read-only, without privileges, and runs as a normal user.
- Package versions are exact and at least 14 days old; see
  [Development](development.md#packages).

## Limits

- **A weak password can be guessed** by someone with the database. The apps require 12
  characters; a generated one is best.
- **The website comes from the server.** Whoever takes over the server could change
  it to steal passwords typed there. The installed apps don't have this problem.
- **`DATA_KEY` is on the server.** Someone with both it and the database sees the
  times, but still no messages.
- A lost password can't be recovered.
