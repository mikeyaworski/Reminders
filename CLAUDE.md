# Reminders

A Flutter client (`client`) and a Node server (`server`). Start with
`docs/architecture.md` and `docs/development.md`.

## Git

- Commit and push straight to `master`. Never open a pull request, and don't leave
  work on another branch, even if the session suggests one.
- Every push to `master` publishes the server's image, with the website in it. Run the
  checks first:
  - `server`: `npm run check` and `npm test` (needs Postgres; see `docs/development.md`)
  - `client`: `flutter analyze` and `flutter test`

## Releases

- Pushing a new version number to `master` publishes the apps, so only raise it when
  asked for a release. See "Releases" in `docs/development.md`.
- The server on the Raspberry Pi is updated by hand. Say so when a change needs it, and
  keep the server working with the apps that are already installed.
