# 2. Set up the services

Collect these for the next step:

| From | What |
|---|---|
| Supabase | Database address, and a certificate file |
| Cloudflare | Tunnel token |
| Firebase, for Android | Two JSON files |

## Supabase

Use a new project or the one you have. The server only touches its own schema,
`reminders_app`.

1. Choose **Connect > Session pooler** and note the address, without anything from a
   `?` on.
2. Under **Database > Settings > SSL Configuration**, download the certificate.

## Cloudflare

The tunnel makes the Raspberry Pi reachable without opening a port at home. It needs
a domain on Cloudflare.

1. Open **Networking > Tunnels** and choose **Create a tunnel**. Don't reuse the
   tunnel of another server, such as the bot's: requests would go to either one.
2. Choose Docker, and copy only the token from the command: the long text after
   `--token`. Don't run the command.
3. In the tunnel, choose **Routes > Add route > Published application**:
   - Hostname: such as `reminders.<your domain>`
   - Service URL: `http://reminders:4000`

Don't add Cloudflare Access to it; the apps can't get through its login page.

## Firebase

Skip this without Android.

1. Create a project at https://console.firebase.google.com. Turn Analytics off.
2. Add an **Android** app with the package name `com.remindersapp.reminders`.
3. Download `google-services.json`, and skip the steps after that.
4. Under **Project settings > Service accounts**, choose **Generate new private
   key**. This file is a secret.

**Check:** you have an address, a token and up to three files.

Next: [Run it on the Raspberry Pi](3-raspberry-pi.md)
