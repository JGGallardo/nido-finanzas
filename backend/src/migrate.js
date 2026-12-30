import { readdir, readFile } from 'node:fs/promises';
import { createDatabasePool } from './database.js';
export async function migrate(pool) {
  const db = await pool.connect();
  try {
    await db.query('BEGIN');
    await db.query('SELECT pg_advisory_xact_lock(71302601)');
    await db.query('CREATE TABLE IF NOT EXISTS nido_migrations (name TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now())');
    const directory = new URL('../migrations/', import.meta.url);
    for (const file of (await readdir(directory)).filter(f => f.endsWith('.sql')).sort()) {
      if ((await db.query('SELECT name FROM nido_migrations WHERE name=$1', [file])).rows.length) continue;
      const sql = (await readFile(new URL(file, directory), 'utf8')).replace(/^BEGIN;\s*|^COMMIT;\s*$/gm, '');
      await db.query(sql);
      await db.query('INSERT INTO nido_migrations(name) VALUES ($1)', [file]);
    }
    await db.query('COMMIT');
  } catch (error) { await db.query('ROLLBACK'); throw error; }
  finally { db.release(); }
}
if (process.argv[1]?.replaceAll('\\', '/').endsWith('/src/migrate.js')) {
  const pool = createDatabasePool();
  try { await migrate(pool); console.log('Nido database migrations applied.'); } finally { await pool.end(); }
}
