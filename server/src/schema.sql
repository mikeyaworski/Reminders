-- Runs at every start. A schema of its own keeps the tables out of Supabase's
-- public API, which only covers the "public" schema.
CREATE SCHEMA IF NOT EXISTS reminders_app;

-- wrapped_key is the key of the user's messages, encrypted with their password.
CREATE TABLE IF NOT EXISTS reminders_app.users (
  id SERIAL PRIMARY KEY,
  username TEXT UNIQUE NOT NULL,
  login_hash TEXT NOT NULL,
  wrapped_key TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS reminders_app.invites (
  code_hash TEXT PRIMARY KEY,
  created TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS reminders_app.sessions (
  id SERIAL PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES reminders_app.users(id) ON DELETE CASCADE,
  token_hash TEXT UNIQUE NOT NULL,
  last_used TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- data is encrypted with the server's DATA_KEY. In it are the times, and the
-- message, which was encrypted by the device before.
CREATE TABLE IF NOT EXISTS reminders_app.reminders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id INTEGER NOT NULL REFERENCES reminders_app.users(id) ON DELETE CASCADE,
  data TEXT NOT NULL
);

-- Reminders that went off, so that devices can catch up on what they missed.
-- Encrypted in the same way.
CREATE TABLE IF NOT EXISTS reminders_app.notifications (
  id BIGSERIAL PRIMARY KEY,
  owner_id INTEGER NOT NULL REFERENCES reminders_app.users(id) ON DELETE CASCADE,
  data TEXT NOT NULL
);

-- "new" until someone opens the app, and "unread" if marked so by hand, which
-- opening the app doesn't change.
ALTER TABLE reminders_app.notifications ADD COLUMN IF NOT EXISTS
  state TEXT NOT NULL DEFAULT 'read' CHECK (state IN ('new', 'unread', 'read'));

-- Where to send push notifications. Logging out removes the device.
CREATE TABLE IF NOT EXISTS reminders_app.devices (
  token TEXT PRIMARY KEY,
  session_id INTEGER NOT NULL REFERENCES reminders_app.sessions(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('fcm', 'web'))
);

-- Values are encrypted with DATA_KEY too.
CREATE TABLE IF NOT EXISTS reminders_app.settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
