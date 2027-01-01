# 3. Server

## Database

With Supabase, a new or an existing project. The server makes its own tables in a
separate schema, `reminders_app`, and touches nothing else.

1. In the project, choose **Connect > Session pooler** and copy the address. Leave
   off anything from a `?` on.
2. Under **Database > Settings > SSL Configuration**, download the certificate.

## Settings

If you skipped Firebase, first run `Copy-Item server\.env.example server\.env.prod`.

1. Add the certificate:

   ```powershell
   Add-Content server\.env.prod ("DATABASE_CA=" + [Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\Downloads\<certificate>.crt")))
   ```

2. Add a new encryption key. This needs the local server to be running:

   ```powershell
   Add-Content server\.env.prod ("DATA_KEY=" + (docker compose exec -T server npm run -s new-key))
   ```

3. Open `server\.env.prod` and add the rest:

   ```
   DATABASE_URL='postgresql://<user>:<password>@<host>:5432/postgres'
   TRUST_PROXY=1
   VAPID_SUBJECT=mailto:<your email>
   ```

   Special characters in the password have to be
   [percent-encoded](https://developer.mozilla.org/en-US/docs/Glossary/Percent-encoding),
   such as `%40` for `@`.

4. **Save `DATA_KEY` in your password manager.** Without it, the database is useless.

| Setting | What it is for |
|---|---|
| `DATABASE_URL`, `DATABASE_CA` | The database, and the certificate it has to show |
| `DATA_KEY` | Encrypts the database. Never change it later. |
| `TRUST_PROXY` | Number of proxies in front, to see real addresses when limiting logins |
| `GOOGLE_SERVICES`, `FIREBASE_SERVICE_ACCOUNT` | Notifications on Android |
| `VAPID_SUBJECT` | Contact for browsers' push services. Apple requires a real one. |

## Upload

Your server needs Docker with `docker compose` version 2.

1. Pack and copy:

   ```powershell
   cd client; flutter build web --release --no-web-resources-cdn; cd ..
   ```
   ```powershell
   tar --exclude=server/.env --exclude=server/.env.prod -czf reminders.tgz docker-compose.prod.yml docker-compose.tunnel.yml server client/build/web
   ```
   ```powershell
   scp reminders.tgz <user>@<server>:reminders.tgz
   ```
   ```powershell
   scp server/.env.prod <user>@<server>:reminders.env
   ```

2. On the server:

   ```bash
   mkdir -p reminders && tar -xzf reminders.tgz -C reminders
   mv reminders.env reminders/server/.env && chmod 600 reminders/server/.env
   cd reminders
   ```

3. Start it, still on the server. If a Cloudflare tunnel **in Docker** will lead to
   it, as with Utility-Discord-Bot:

   ```bash
   docker compose -f docker-compose.prod.yml -f docker-compose.tunnel.yml up -d --build
   ```

   Otherwise:

   ```bash
   docker compose -f docker-compose.prod.yml up -d --build
   ```

The first joins the tunnel's network, `deploy_app-network`. If `docker network ls`
shows another name for it, put `TUNNEL_NETWORK=<name>` in front of the command.

**Check**, on the server:

```bash
curl http://localhost:4000/api/health   # {"status":"ok"}
docker logs reminders                   # "Listening on ...", and no errors
```

Next: [HTTPS](4-https.md)
