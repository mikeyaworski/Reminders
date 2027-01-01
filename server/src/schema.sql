-- Runs at every start. A schema of its own keeps the tables out of Supabase's
-- public API, which only covers the "public" schema.
CREATE SCHEMA IF NOT EXISTS reminders_app;

CREATE TABLE IF NOT EXISTS reminders_app.users (
  id SERIAL PRIMARY KEY,
  username TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS reminders_app.sessions (
  id SERIAL PRIMARY KEY,
  user_id INTEGER NOT NULL REFERENCES reminders_app.users(id) ON DELETE CASCADE,
  token_hash TEXT UNIQUE NOT NULL,
  last_used TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Times are epoch seconds and intervals are seconds.
CREATE TABLE IF NOT EXISTS reminders_app.reminders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id INTEGER NOT NULL REFERENCES reminders_app.users(id) ON DELETE CASCADE,
  time BIGINT NOT NULL,
  end_time BIGINT,
  max_occurrences INTEGER,
  interval BIGINT,
  message TEXT NOT NULL
);

-- Reminders that went off, so that devices can catch up on what they missed.
CREATE TABLE IF NOT EXISTS reminders_app.notifications (
  id BIGSERIAL PRIMARY KEY,
  owner_id INTEGER NOT NULL REFERENCES reminders_app.users(id) ON DELETE CASCADE,
  time BIGINT NOT NULL,
  message TEXT NOT NULL
);

-- Where to send push notifications. Logging out removes the device.
CREATE TABLE IF NOT EXISTS reminders_app.devices (
  token TEXT PRIMARY KEY,
  session_id INTEGER NOT NULL REFERENCES reminders_app.sessions(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('fcm', 'web'))
);

CREATE TABLE IF NOT EXISTS reminders_app.settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL
);
