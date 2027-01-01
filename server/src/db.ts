import { readFileSync } from 'node:fs';
import pg from 'pg';

// Epoch seconds and ids stay far below the limit of a JavaScript number.
pg.types.setTypeParser(pg.types.builtins.INT8, Number);

const ca = process.env.DATABASE_CA;
export const pool = new pg.Pool({
  connectionString: process.env.DATABASE_URL,
  // Supabase's free plan has few connections to share.
  max: 4,
  // Encrypts the connection, and refuses servers without this certificate.
  ...ca && { ssl: { ca: Buffer.from(ca, 'base64').toString() } },
});
// Otherwise a dropped idle connection would end the process.
pool.on('error', err => console.error('Database connection lost:', err.message));

export async function migrate(): Promise<void> {
  await pool.query(readFileSync(new URL('schema.sql', import.meta.url), 'utf8'));
}
