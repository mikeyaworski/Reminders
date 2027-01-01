# 4. HTTPS

The server only listens on its own machine. Choose one way to reach it.

## Cloudflare Tunnel

For access from anywhere, including friends. Needs a domain on Cloudflare.

1. In Cloudflare's dashboard, open your tunnel, or create one.
2. Choose **Routes > Add route > Published application**.
3. Enter a hostname, such as `reminders.<your domain>`, and the service:

   | The tunnel runs | Service |
   |---|---|
   | In Docker, and you used `docker-compose.tunnel.yml` | `http://reminders:4000` |
   | Directly on the server | `http://localhost:4000` |

Don't put Cloudflare Access in front; the apps can't get through its login page.

## Tailscale

For your own devices only, each with Tailscale installed. On the server:

```bash
tailscale serve --bg 4000
```

It prints the address. Devices get no desktop notifications while Tailscale is off.

## Your own proxy

Point Caddy, nginx or similar at `http://127.0.0.1:4000`. It must not buffer
responses, and has to keep connections open for more than 20 seconds of silence.

**Check:** `https://<address>/api/health` shows `{"status":"ok"}` on your phone.

Next: [Accounts](5-accounts.md)
