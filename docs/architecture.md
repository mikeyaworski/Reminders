# Architecture

```mermaid
flowchart LR
  subgraph Devices
    D[Windows, macOS]
    A[Android]
    W[Browsers, iPad]
  end
  D & A & W -- "HTTPS, live connection" --> C[Cloudflare Tunnel or Tailscale] --> S[Server on the Raspberry Pi]
  S --> P[(Postgres at Supabase)]
  S -- push --> F[Firebase] --> A
  S -- push --> B[Browser push services] --> W
```

## Parts

- **Server**: one Node process with Express, in a Docker image. It keeps reminders, decides
  when they are due and notifies devices. It also serves the website.
- **Database**: only storage. Everything about a reminder is encrypted in it.
- **App**: one Flutter codebase. Notifications, tray, encryption and key storage are
  native code for each platform, not plugins, to depend on fewer packages.

## The life of a reminder

1. The app encrypts the message, and sends it with the time and repetition.
2. The server encrypts the whole reminder again, stores it, and sets a timer with
   `cron`. At each start it sets the timers of all stored reminders.
3. When due, the server stores a notification, sends it to connected devices and
   pushes it to the others.
4. The device decrypts the message and shows it.
5. Repeating reminders get their next timer. Others are deleted.

The scheduler is the one from Utility-Discord-Bot. As timers are in memory, **only
one server may run**.

## How notifications arrive

| Device | How | When the app is closed |
|---|---|---|
| Windows, macOS | The live connection | Works from the tray or menu bar. After quitting, missed ones show at the next start. |
| Android | Firebase | Works |
| Browsers, iPad | Web Push | Works |

The live connection is a stream of server-sent events, `GET /api/events`. Devices say
which notification they saw last, and get what they missed. The last 100 per person
are kept.

Once a notification is read or deleted, computers and open pages take it away when the
event `changed` makes them load the list again. Phones get an invisible push with the IDs.
Browsers don't allow those, so theirs stay until the page is open.

## API

All under `/api`, as JSON. Apps send a token, browsers a cookie.

| Request | |
|---|---|
| `GET /health` | Needs no login |
| `POST /signup`, `/login`, `/logout`, `/password` | Accounts |
| `GET /me` | Username and encrypted key |
| `GET /reminders`, `POST /reminders` | List, create |
| `PUT /reminders/:id`, `DELETE /reminders/:id` | Change, delete |
| `GET /notifications` | The last 100 that were sent |
| `PUT /notifications`, `POST /notifications/seen` | Mark some as read or unread, or all new ones up to one as read |
| `DELETE /notifications?ids=1,2` or `?through=2` | Delete some of them, or all up to one |
| `GET /events` | The live connection |
| `GET /push`, `POST /devices` | Settings for push, and registering a device |

A reminder has `id`, `message` (encrypted), `time`, `end_time`, `max_occurrences`,
`interval`, `sensitive` and `silent`. The server adds `next_time` and `created`. Times are seconds since 1970, intervals seconds.

## Tables

In the schema `reminders_app`; see `server/src/schema.sql`. It runs at every start.

| Table | |
|---|---|
| `users` | Username, login check, encrypted message key |
| `invites` | Unused invite codes, hashed |
| `sessions` | Logged-in devices, with hashed tokens |
| `devices` | Push addresses, deleted with their session |
| `reminders`, `notifications` | Owner, and encrypted data. For notifications also whether they were read |
| `settings` | The encrypted key for Web Push |
