// Prints a code that lets one person create an account: npm run invite
import { createInvite } from './auth.ts';
import { migrate, pool } from './db.ts';

await migrate();
console.log(`Invite code, for one account within a week: ${await createInvite()}`);
await pool.end();
