# 1. Publish the image

GitHub builds the image for every push to `master`, like for Utility-Discord-Bot. It
contains the server and the website, but no secrets.

Under another name than `mikeyaworski`? First replace it in
`.github/workflows/server.yml` and `deploy/docker-compose.yml`.

1. Create a repository `Reminders` on GitHub, without any files. It can be private.
2. On [Docker Hub](https://app.docker.com/settings/personal-access-tokens), create an
   access token with **Read & Write**.
3. In the GitHub repository, open **Settings > Secrets and variables > Actions** and
   add it as the repository secret `DOCKERHUB_TOKEN`.
4. Push:

   ```powershell
   git remote add origin git@github.com:mikeyaworski/Reminders.git
   ```
   ```powershell
   git push -u origin master
   ```

**Check:** under **Actions**, the run `Server` is green, and
https://hub.docker.com/r/mikeyaworski/reminders shows `latest`.

To publish from your computer instead, see
[Development](development.md#publish-the-image-without-github).

Next: [Set up the services](2-services.md)
