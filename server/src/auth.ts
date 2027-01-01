import type { NextFunction, Request, Response } from 'express';
import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto';
import { pool } from './db.ts';

export type Session = { id: number, user_id: number, username: string };

const COOKIE = 'session';
const YEAR_MS = 365 * 24 * 60 * 60 * 1000;

function derive(password: string, salt: Buffer): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    scrypt(password.normalize('NFKC'), salt, 32, { N: 2 ** 15, r: 8, p: 3, maxmem: 2 ** 26 }, (err, key) => {
      if (err) reject(err);
      else resolve(key);
    });
  });
}

export async function hashPassword(password: string): Promise<string> {
  const salt = randomBytes(16);
  return `${salt.toString('hex')}:${(await derive(password, salt)).toString('hex')}`;
}

async function verifyPassword(password: string, stored: string): Promise<boolean> {
  const [salt, key] = stored.split(':').map(part => Buffer.from(part, 'hex'));
  return timingSafeEqual(await derive(password, salt), key);
}

const hashToken = (token: string) => createHash('sha256').update(token).digest('hex');

// Takes the place of the stored hash for unknown users, so that they take as
// long as known ones.
const dummyHash = hashPassword(randomBytes(16).toString('hex'));

const MAX_FAILURES = 10;
const FAILURE_WINDOW_MS = 15 * 60 * 1000;
const failures = new Map<string, { count: number, until: number }>();

/** POST /api/login. Browsers pass `cookie` and get the token where scripts can't read it. */
export async function login(req: Request, res: Response): Promise<void> {
  const { username, password, cookie } = req.body ?? {};
  if (typeof username !== 'string' || typeof password !== 'string' || password.length > 1024) {
    res.status(400).json({ error: 'Enter a username and password.' });
    return;
  }
  const ip = req.ip ?? '';
  const now = Date.now();
  for (const [key, { until }] of failures) if (until < now) failures.delete(key);
  // Counted before checking, so that parallel attempts can't get around the limit.
  const attempt = failures.get(ip) ?? { count: 0, until: now + FAILURE_WINDOW_MS };
  if (attempt.count >= MAX_FAILURES) {
    res.status(429).json({ error: 'Too many attempts. Try again in 15 minutes.' });
    return;
  }
  attempt.count++;
  failures.set(ip, attempt);

  const { rows: [user] } = await pool.query(
    'SELECT id, password_hash FROM reminders_app.users WHERE username = $1', [username]);
  const valid = await verifyPassword(password, user?.password_hash ?? await dummyHash);
  if (!user || !valid) {
    res.status(401).json({ error: 'Wrong username or password.' });
    return;
  }
  failures.delete(ip);

  const token = randomBytes(32).toString('base64url');
  await pool.query(
    'INSERT INTO reminders_app.sessions (user_id, token_hash) VALUES ($1, $2)', [user.id, hashToken(token)]);
  if (cookie === true) {
    res.cookie(COOKIE, token, { httpOnly: true, sameSite: 'strict', secure: req.secure, maxAge: YEAR_MS });
    res.json({});
  } else {
    res.json({ token });
  }
}

export async function requireAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const token = req.headers.authorization?.match(/^Bearer (\S+)$/)?.[1]
    ?? req.headers.cookie?.match(/(?:^|;\s*)session=([\w-]+)/)?.[1];
  // A session ends once it hasn't been used for a year.
  const { rows: [session] } = token ? await pool.query<Session>(
    `UPDATE reminders_app.sessions s SET last_used = now() FROM reminders_app.users u
     WHERE u.id = s.user_id AND s.token_hash = $1 AND s.last_used > now() - interval '1 year'
     RETURNING s.id, s.user_id, u.username`, [hashToken(token)]) : { rows: [] };
  if (!session) {
    res.status(401).json({ error: 'Log in first.' });
    return;
  }
  res.locals.session = session;
  next();
}

export async function logout(_req: Request, res: Response): Promise<void> {
  await pool.query('DELETE FROM reminders_app.sessions WHERE id = $1', [res.locals.session.id]);
  res.clearCookie(COOKIE, { httpOnly: true, sameSite: 'strict' });
  res.json({});
}
