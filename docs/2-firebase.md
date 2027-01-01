# 2. Firebase

Wakes Android phones when a reminder is due. Skip this without Android. Firebase
can't read the reminders.

1. Create a project at https://console.firebase.google.com. Turn Analytics off.
2. Add an **Android** app with the package name `com.remindersapp.reminders`.
3. Download `google-services.json`. Skip the steps after that; no code is needed.
4. Open **Project settings > Service accounts** and choose **Generate new private
   key**. This second file is a secret.
5. Add both to the production settings:

   ```powershell
   Copy-Item server\.env.example server\.env.prod
   ```
   ```powershell
   Add-Content server\.env.prod ("GOOGLE_SERVICES=" + [Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\Downloads\google-services.json")))
   ```
   ```powershell
   Add-Content server\.env.prod ("FIREBASE_SERVICE_ACCOUNT=" + [Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\Downloads\<second file>.json")))
   ```

6. Delete the second file from Downloads.

**Check:** `server\.env.prod` ends with two long lines. Git ignores this file.

The apps get what they need from the server, so they don't have to be rebuilt.

Next: [Server](3-server.md)
