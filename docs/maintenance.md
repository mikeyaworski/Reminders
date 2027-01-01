# Maintenance

On the Raspberry Pi, in `~/reminders`.

| | |
|---|---|
| Update | `docker compose pull && docker compose up -d` |
| Logs | `docker compose logs --tail 100` |
| Restart, also after changing `.env` | `docker compose up -d --force-recreate` |
| Stop | `docker compose down` |
| Free space after updates | `docker image prune` |

New versions come from [pushing to `master`](1-image.md). Copy
`deploy/docker-compose.yml` again only if it changed. The apps
[update themselves](4-apps.md#updates).

To go back to an older version, replace `latest` in `docker-compose.yml` with one of
the tags on Docker Hub.

## Power and internet

One-time reminders that were due while the Raspberry Pi was off are sent once it is
back. Repeating ones wait for their next time. While the internet is down, due
reminders wait for it.

## Backups

You need both:

- **`DATA_KEY`**, in your password manager.
- **The database**, as the free Supabase plan makes no backups you can restore:

  ```bash
  docker run --rm postgres:17 pg_dump "$(docker exec reminders printenv DATABASE_URL)" --schema reminders_app > reminders-backup.sql
  ```

  The image's version must not be older than the database's. To restore into an
  empty database, stop the server and run:

  ```bash
  docker run --rm -i postgres:17 psql "<database address>" < reminders-backup.sql
  ```

## Problems

| What you see | What to do |
|---|---|
| `Set DATA_KEY in .env` | It is missing, or not 32 bytes as Base64. See [About `DATA_KEY`](3-raspberry-pi.md#about-data_key). |
| `unknown shorthand flag: 'd'` or `'compose' is not a docker command` | Docker has no Compose. See [Install Docker](3-raspberry-pi.md#install-docker). |
| `DATA_KEY is not the one...` | Put the original key back. If it is gone, so are the reminders: run `DROP SCHEMA reminders_app CASCADE` and start over. |
| `password authentication failed` | Percent-encode the password in `DATABASE_URL`, and put the whole value in single quotes. |
| `self-signed certificate` | `DATABASE_CA` is missing, or from another project. |
| `ENOTFOUND` or `ENETUNREACH` for the database | Use the **session pooler** address, not the direct one. |
| `GOOGLE_SERVICES has no Android app` | Add the app in Firebase with the exact package name, and download the file again. |
| Cloudflare shows error 502 | The route's service URL has to be `http://reminders:4000`. Also check that the server runs, with the logs. |
| "Too many attempts" | Wait 15 minutes, or restart the server. |
| Cloudflare shows error 1033 | The tunnel isn't running. Check `COMPOSE_PROFILES` and the token in `.env`. |
| `no matching manifest` or `exec format error` | The Raspberry Pi OS is a 32-bit one. Install the 64-bit one. |
| `permission denied` for Docker | Log out and in again after the `usermod` command. |
| No notifications on Android | Look for a bar at the top of the app. Then allow notifications, and set the app's battery use to unrestricted. |
| No notifications on Windows or Mac | The app has to run in the tray or menu bar. Choose **Account icon > Settings > Send a test notification**, which says what is wrong. Check Do Not Disturb. |
| The Mac app says that the system refuses notifications | Allow them for Reminders in System Settings > Notifications. Apple's own app has the same name. Until then, the window comes up when a reminder is due. |
| A notification says "Open the app to read it." | That device has lost its key. Log in again. |
| "GitHub answered with 404" when checking for updates | There is no release yet, or the repository is private. |
| Every reminder arrives twice | Two servers use the same database. Stop one. |
| A daily reminder is an hour off | Repeats are a fixed number of hours, so they shift with daylight saving. Edit the time. |
