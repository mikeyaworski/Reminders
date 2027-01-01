# Docs

The server runs on a Raspberry Pi as a ready-made Docker image. Nothing is built
there, and nothing has to run on your computer.

## Deploy it

1. [Publish the image](1-image.md): GitHub builds it and puts it on Docker Hub
2. [Set up the services](2-services.md): Supabase, Cloudflare and Firebase
3. [Run it on the Raspberry Pi](3-raspberry-pi.md)
4. [Install the apps](4-apps.md): Windows, Android, macOS, iPad

Without a domain on Cloudflare, use [Tailscale](tailscale.md) for part of steps 2 and 3.

## Use it

- [Accounts](accounts.md): add friends, passwords, delete someone
- [Maintenance](maintenance.md): updates, logs, backups, problems

## Understand or change it

- [Architecture](architecture.md): the parts, and how a reminder reaches a device
- [Security](security.md): what is encrypted, and who can see what
- [Development](development.md): run it locally, tests, packages, releases

## For AI agents

- Read [Architecture](architecture.md) first, then follow the numbered docs.
- These need the human: accounts and projects at GitHub, Docker Hub, Supabase,
  Cloudflare and Firebase, the keys from them, and choosing passwords.
- Never print, commit or copy elsewhere: the `.env` on the Raspberry Pi and the
  Firebase service account key. Losing `DATA_KEY` loses all reminders.
- Each numbered doc ends with a check. Don't go on until it passes.
- Never run two servers on one database: every reminder would be sent twice.
