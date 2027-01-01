# 1. Run it locally

The server, its packages and its database run in containers, which see none of this
computer's files.

1. Build the website:

   ```powershell
   cd client; flutter build web --release --no-web-resources-cdn; cd ..
   ```

2. Start everything:

   ```powershell
   Copy-Item server\.env.example server\.env
   docker compose up -d --build
   ```

3. Make an invite code:

   ```powershell
   docker compose exec server npm run invite
   ```

4. Open http://localhost:4000, choose **Create an account** and enter the code.

**Check:** a reminder for `10 seconds` shows up under Past.

The apps work with it too, on this computer: enter `localhost:4000` as the server.

Stop it with `docker compose down`. Add `-v` to also delete the local database.

Next: [Firebase](2-firebase.md)
