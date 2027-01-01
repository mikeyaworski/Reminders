# 2. Set up the services

Collect these for the next step:

| From | What |
|---|---|
| Supabase | Database address, and a certificate file |
| Cloudflare, or [Tailscale](tailscale.md) without a domain | Tunnel token |
| Firebase, for Android | Two JSON files |

## Supabase

Use a new project or the one you have. The server only touches its own schema,
`reminders_app`. For a new project, generate a password, save it, and turn off
**Enable Data API**; the app doesn't use it.

1. Click the green **Connect** button at the top of the project, and choose
   **Direct (Connection string)**.
2. Below that, select **Session pooler** as the method, not the direct connection or
   the transaction pooler. Copy the address, without anything from a `?` on:

   ```
   postgresql://postgres.<project>:[YOUR-PASSWORD]@<...>.pooler.supabase.com:5432/postgres
   ```

3. Open **Database** in the sidebar, then **Settings**. Under **SSL Configuration**,
   click **Download Certificate**. With it, the server can tell that it talks to the
   real database.

## Cloudflare

**No domain on Cloudflare?** Skip this part and use [Tailscale](tailscale.md) instead.

The tunnel makes the Raspberry Pi reachable without opening a port at home. The whole
domain has to use Cloudflare's nameservers, but can stay at another registrar.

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
2. Add an **Android** app with the package name `com.mikeyaworski.reminders`.
3. Download `google-services.json`, and skip the steps after that.
4. Under **Project settings > Service accounts**, choose **Generate new private
   key**. This file is a secret.

**Check:** you have an address, a token unless you use Tailscale, and up to three files.

Next: [Run it on the Raspberry Pi](3-raspberry-pi.md)
