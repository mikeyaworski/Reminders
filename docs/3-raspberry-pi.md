# 3. Run it on the Raspberry Pi

Needs the 64-bit Raspberry Pi OS: `dpkg --print-architecture` has to print `arm64`.
Any other Linux server with Docker works the same way.

## Install Docker

On the Raspberry Pi, check whether it is there, with Compose:

```bash
docker compose version
```

If that fails, install it. If `docker` itself exists, it came from Debian without
Compose; first run `sudo apt-get remove docker.io`, which keeps your containers.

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

In the editor, fill in the address, the token and your email. Without Cloudflare,
delete its two lines. Save with `Ctrl+O`, `Enter`, and leave with `Ctrl+X`.

**Save the `DATA_KEY` in your password manager.** Without it, the database is
unreadable. Also delete the private key from Downloads.

### About `DATA_KEY`

It has to be exactly 32 random bytes as Base64: 44 characters ending in `=`. The
server encrypts the database with AES-256, which needs a key of that size, and refuses
anything else, such as a password. Never change it after the first start.

The command above makes one. To make it in PowerShell instead, and copy it:

```powershell
$b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b) | Set-Clipboard
```

## Start it

```bash
docker compose up -d
docker compose logs
```

It also starts by itself after a reboot.

**Without Cloudflare**, now [set up Tailscale](tailscale.md).

## Create your account

```bash
docker exec reminders npm run invite
```

Open `https://reminders.<your domain>`, choose **Create an account** and enter the
code.

**Check:** a reminder for `10 seconds` shows up under **Past**. If not, see
[Problems](maintenance.md#problems).

Next: [Install the apps](4-apps.md)
