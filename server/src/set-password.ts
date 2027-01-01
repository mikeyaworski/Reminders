// Creates a user, or changes the password of one and logs them out everywhere.
// npm run set-password -- <username>
import { stdin, stdout } from 'node:process';
import { createInterface } from 'node:readline/promises';
import { hashPassword } from './auth.ts';
import { migrate, pool } from './db.ts';

const username = process.argv[2];
if (!username) {
  console.error('Usage: npm run set-password -- <username>');
  process.exit(1);
}
const rl = createInterface({ input: stdin, output: stdout });
const password = await rl.question('New password (shown as you type): ');
rl.close();
if (password.length < 10) {
  console.error('Use at least 10 characters.');
  process.exit(1);
}
await migrate();
const { rows: [user] } = await pool.query(
  `INSERT INTO reminders_app.users (username, password_hash) VALUES ($1, $2)
   ON CONFLICT (username) DO UPDATE SET password_hash = excluded.password_hash RETURNING id`,
  [username, await hashPassword(password)]);
await pool.query('DELETE FROM reminders_app.sessions WHERE user_id = $1', [user.id]);
await pool.end();
console.log(`${username} can now log in.`);
