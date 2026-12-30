// Local review server only. Production uses PostgreSQL through src/server.js.
import { resolve } from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import { createApp } from './src/app.js';
import { migrate } from './src/migrate.js';
if (process.env.NODE_ENV === 'production') throw new Error('The review server cannot run in production.');
const port = Number(process.env.PREVIEW_PORT ?? 8082);
const engine = new PGlite(resolve('.preview-data'));
let queue = Promise.resolve();
const pool = {
  async connect() {
    const previous = queue; let unlock;
    queue = new Promise(resolve => { unlock = resolve; }); await previous;
    return { query: (sql, values) => values ? engine.query(sql, values) : engine.exec(sql).then(results => results.at(-1) ?? { rows: [] }), release: () => unlock() };
  },
  async query(sql, values) { const db = await this.connect(); try { return await db.query(sql, values); } finally { db.release(); } },
};
await migrate(pool);
const origin = `http://127.0.0.1:${port}`;
const server = createApp({ pool, appOrigin: origin, secureCookies: false, webDirectory: resolve('../build/web') }).listen(port, '127.0.0.1', () => console.log(`Nido family review: ${origin}/nido-finanzas/`));
process.on('SIGINT', () => server.close(() => engine.close()));
process.on('SIGTERM', () => server.close(() => engine.close()));
