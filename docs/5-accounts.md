# 5. Accounts

Accounts can only be made with an invite code. Each code works once, for a week.

## Add someone, or yourself

1. On the server:

   ```bash
   docker exec reminders npm run invite
   ```

2. They open `https://<address>`, or [the app](6-apps.md), choose **Create an
   account** and enter the code with a username and password of their choice.

A friend needs three things from you: the address, a code, and the app. Everyone has
their own reminders, and you can't read theirs.

## Passwords

**Nobody can reset a password.** It encrypts the reminders, so without it they are
lost. Keep it in a password manager.

Change it under the account icon. Other devices then have to log in again.

If someone forgot theirs but is still logged in somewhere, they can copy their
reminders from there. Then delete the account and invite them again.

## Delete someone

```bash
docker exec reminders npm run delete-user -- <username>
docker restart reminders
```

This also deletes their reminders, at once and for good.

**Check:** you can log in at `https://<address>` and create a reminder.

Next: [Apps](6-apps.md)
