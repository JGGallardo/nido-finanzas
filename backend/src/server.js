import { createApp } from './app.js';
import { createDatabasePool } from './database.js';
import { migrate } from './migrate.js';
const port = Number(process.env.PORT ?? 3000);
if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('Invalid PORT');
const pool = createDatabasePool();
await migrate(pool);
const server = createApp({ pool }).listen(port, '0.0.0.0', () => console.log(`Nido Finanzas API listening on port ${port}`));
const timer = setInterval(() => Promise.all([
  pool.query('DELETE FROM auth_sessions WHERE expires_at<now() OR last_seen_at<now()-interval \'12 hours\''),
  pool.query('DELETE FROM auth_rate_limits WHERE expires_at<now()'),
]).catch(error => console.error('Nido session cleanup:', error.code)), 3600000);
timer.unref();
process.on('SIGTERM', () => { clearInterval(timer); server.close(() => pool.end()); });
