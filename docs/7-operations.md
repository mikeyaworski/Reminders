# 7. Updates, backups and problems

## Update the server

Repeat [Upload](3-server.md#upload). `.env.prod` only has to be copied again if it
changed; otherwise leave out its `scp`, `mv` and `chmod`. One-time reminders that were due
during the restart are sent right after it; repeating ones wait for their next time.

Update the apps by [installing](6-apps.md) them again. They stay logged in.

## Backups

You need both:

- **`DATA_KEY`**, in your password manager.
- **The database.** On the server:

  ```bash
  docker run --rm postgres:17 pg_dump "$(docker exec reminders printenv DATABASE_URL)" --schema reminders_app > reminders-backup.sql
  ```

  The image's version must not be older than the database's. To restore into an
  empty database, stop the server and run:

  ```bash
  docker run --rm -i postgres:17 psql "<database address>" < reminders-backup.sql
  ```

## Logs

```bash
docker logs --tail 100 reminders
```

## Problems

| What you see | What to do |
|---|---|
| `Set DATA_KEY in server/.env` | Add it; see [Settings](3-server.md#settings). |
| `DATA_KEY is not the one...` | Put the original key back. If it is gone, so are the reminders: run `DROP SCHEMA reminders_app CASCADE` and start over. |
| `password authentication failed` | Percent-encode the password in `DATABASE_URL`, and put the whole value in single quotes. |
| `self-signed certificate` | `DATABASE_CA` is missing, or from another project. |
| `ENOTFOUND` or `ENETUNREACH` for the database | Use the **session pooler** address, not the direct one. |
| `GOOGLE_SERVICES has no Android app` | Add the app in Firebase with the exact package name, and download the file again. |
| Cloudflare shows error 502 | The tunnel doesn't reach the server. Check the service in the route, and that you started with `docker-compose.tunnel.yml` if the tunnel is in Docker. |
| "Too many attempts" | Wait 15 minutes, or restart the server. |
| No notifications on Android | Look for a bar at the top of the app. Then allow notifications, and set the app's battery use to unrestricted. |
| No notifications on Windows or Mac | The app has to run in the tray or menu bar. Check Do Not Disturb. |
| A notification says "Open the app to read it." | That device has lost its key. Log in again. |
| Every reminder arrives twice | Two servers use the same database. Stop one. |
| A daily reminder is an hour off | Repeats are a fixed number of hours, so they shift with daylight saving. Edit the time. |
