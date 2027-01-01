# Tailscale instead of Cloudflare

Gives the Raspberry Pi an HTTPS address without a domain of your own, such as
`https://raspberrypi.tail1234.ts.net`. Choose who can reach it:

| | Who | What devices need |
|---|---|---|
| **Serve** | Your own Tailscale devices | Tailscale, turned on |
| **Funnel** | Anyone with the address | Only the app |

Creating an account takes an invite code either way.

## Set it up

1. In `.env`, delete the lines `COMPOSE_PROFILES` and `CLOUDFLARE_TUNNEL_TOKEN`. Keep
   `TRUST_PROXY=1`.
2. Start the server as in [Start it](3-raspberry-pi.md#start-it). If it already ran
   with Cloudflare, first run `docker rm -f reminders-cloudflared`.
3. On the Raspberry Pi, [install Tailscale](https://tailscale.com/download/linux) and
   run `sudo tailscale up`, unless it already runs.
4. Check that nothing else uses the address:

   ```bash
   tailscale serve status
   ```

5. Run **one** of these. If it prints a link, open it, allow HTTPS or Funnel, and run
   the command again if it stopped:

   ```bash
   sudo tailscale serve --bg 4000
   ```
   ```bash
   sudo tailscale funnel --bg 4000
   ```

It prints the address, which also works after a reboot. Use it wherever these docs say
`https://reminders.<your domain>`.

**Check:** `https://<address>/api/health` shows `{"status":"ok"}` on your phone. For
Funnel, try it with Tailscale turned off. A new address can take some minutes.

Next: [Create your account](3-raspberry-pi.md#create-your-account)

## Good to know

- If step 4 shows something on port 443, add `--https=8443` before `--bg`. The address
  then ends with `:8443`.
- To switch between the two, run the other command. To stop, run
  `sudo tailscale serve reset`, which clears everything that Tailscale serves there.
- With Serve, Windows and Mac only get notifications while Tailscale is on. Android,
  browsers and iPads get theirs through push services, but need Tailscale to open or
  change reminders.
- The address, with the names of your Raspberry Pi and Tailscale network, appears in
  public certificate logs. That gives nobody access.
