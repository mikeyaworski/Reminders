# Docs

## Deploy it

Follow these in order. The first deployment takes all of them.

1. [Run it locally](1-local.md)
2. [Firebase](2-firebase.md), for notifications on Android
3. [Server](3-server.md): database, settings, upload
4. [HTTPS](4-https.md), so that devices can reach it
5. [Accounts](5-accounts.md): yours, and your friends'
6. [Apps](6-apps.md): Windows, Android, macOS, iPad

Afterwards: [Updates, backups and problems](7-operations.md)

## Understand it

- [Architecture](architecture.md): the parts, and how a reminder reaches a device
- [Security](security.md): what is encrypted, and who can see what
- [Development](development.md): where things are, tests, packages, releases

## What you need

| | |
|---|---|
| This computer | Docker, and [Flutter](https://docs.flutter.dev/install) 3.50 or later |
| Server | Any Linux machine with Docker that is always on |
| Database | Postgres 15 or later, such as a free Supabase project |
| Address | A domain on Cloudflare, or Tailscale |
| Android | A free Firebase project |

Commands are for PowerShell in the root of this repository, unless they say
"on the server". Replace everything in `<angle brackets>`.

## For AI agents

- Read [Architecture](architecture.md) first, then follow the numbered docs.
- These need the human: creating accounts and projects at Firebase, Supabase and
  Cloudflare, downloading keys from them, and choosing passwords.
- Never print, commit or copy elsewhere: `server/.env`, `server/.env.prod`, the
  Firebase service account key. Losing `DATA_KEY` loses all reminders.
- Each doc ends with a check. Don't go on until it passes.
- Never run two servers on one database: every reminder would be sent twice.
