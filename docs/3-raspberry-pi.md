# 3. Run it on the Raspberry Pi

Needs the 64-bit Raspberry Pi OS: `dpkg --print-architecture` has to print `arm64`.
Any other Linux server with Docker works the same way.

## Install Docker

On the Raspberry Pi, if it isn't there yet:

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker $USER
```

Then log out and in again. Also make the folder for the next step:

```bash
mkdir -p ~/reminders
```

## Copy the files

On your computer, in this repository. `<pi>` is such as `pi@raspberrypi.local`:

```powershell
scp deploy/docker-compose.yml deploy/.env.example <pi>:reminders/
```
```powershell
scp "$HOME\Downloads\<certificate>.crt" <pi>:reminders/database.crt
```
```powershell
scp "$HOME\Downloads\google-services.json" <pi>:reminders/google-services.json
```
```powershell
scp "$HOME\Downloads\<private key>.json" <pi>:reminders/service-account.json
```

## Settings

On the Raspberry Pi. Without Firebase, leave out the two lines with `.json`:

```bash
cd ~/reminders
cp .env.example .env && chmod 600 .env
echo "DATA_KEY=$(head -c 32 /dev/urandom | base64)" >> .env
echo "DATABASE_CA=$(base64 -w 0 database.crt)" >> .env
echo "GOOGLE_SERVICES=$(base64 -w 0 google-services.json)" >> .env
echo "FIREBASE_SERVICE_ACCOUNT=$(base64 -w 0 service-account.json)" >> .env
rm -f database.crt google-services.json service-account.json
nano .env
```

In the editor, fill in the address, the token and your email. Save with `Ctrl+O`,
`Enter`, and leave with `Ctrl+X`.

**Save the `DATA_KEY` in your password manager.** Without it, the database is
unreadable. Also delete the private key from Downloads.

## Start it

```bash
docker compose up -d
docker compose logs
```

It also starts by itself after a reboot.

## Create your account

```bash
docker exec reminders npm run invite
```

Open `https://reminders.<your domain>`, choose **Create an account** and enter the
code.

**Check:** a reminder for `10 seconds` shows up under **Past**. If not, see
[Problems](maintenance.md#problems).

Next: [Install the apps](4-apps.md)

---

**Without Cloudflare**, for only your own devices: delete the two Cloudflare lines in
`.env`, install [Tailscale](https://tailscale.com/download/linux) and run
`sudo tailscale serve --bg 4000`. It prints the address, for devices with Tailscale.
