// Deletes an account with all its reminders: npm run delete-user -- <username>
import { pool } from './db.ts';

const { rowCount } = await pool.query('DELETE FROM reminders_app.users WHERE username = $1', [process.argv[2]]);
console.log(rowCount ? 'Deleted. Restart the server, so that it forgets the scheduled reminders.' : 'No such user.');
await pool.end();
