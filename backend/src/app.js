import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import { resolve } from 'node:path';
import { familyRoutes } from './families.js';
import { financeRoutes } from './finance.js';
import { ApiError } from './errors.js';

export function createApp({ pool, appOrigin = process.env.APP_ORIGIN ?? (process.env.RAILWAY_PUBLIC_DOMAIN ? `https://${process.env.RAILWAY_PUBLIC_DOMAIN}` : 'http://localhost:3000'), secureCookies = process.env.NODE_ENV === 'production', webDirectory = process.env.WEB_DIRECTORY } = {}) {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', 1);
  app.use(helmet({ contentSecurityPolicy: { directives: { defaultSrc: ["'self'"], scriptSrc: ["'self'", "'wasm-unsafe-eval'"], workerSrc: ["'self'", 'blob:'], connectSrc: ["'self'"], imgSrc: ["'self'", 'data:', 'blob:'], fontSrc: ["'self'", 'data:'], styleSrc: ["'self'", "'unsafe-inline'"], objectSrc: ["'none'"] } }, crossOriginEmbedderPolicy: false }));
  const origins = new Set([appOrigin, ...(process.env.CORS_ORIGIN ?? 'http://localhost:8080,http://127.0.0.1:8081').split(',')]);
  app.use(cors({ origin: (origin, callback) => callback(null, !origin || origins.has(origin)), credentials: true, allowedHeaders: ['Content-Type','Authorization','X-Nido-Client','X-Nido-Request'] }));
  app.use(express.json({ limit: '256kb' }));
  app.get('/health', (_req, res) => res.json({ status: 'ok', service: 'nido-finanzas-api', version: '0.2.0' }));
  app.use('/api', (req, res, next) => {
    res.set('Cache-Control', 'no-store');
    if (!['GET','HEAD','OPTIONS'].includes(req.method) && ((req.get('Content-Type')?.split(';')[0] !== 'application/json' || req.get('X-Nido-Request') !== '1') || (req.get('Origin') && !origins.has(req.get('Origin'))))) return next(new ApiError(403, 'INVALID_ORIGIN', 'La solicitud no está permitida.'));
    next();
  });
  const cookieName = secureCookies ? '__Host-nido_session' : 'nido_session';
  app.use('/api/v1', familyRoutes(pool, { secureCookies, cookieName, appOrigin }));
  app.use('/api/v1', financeRoutes(pool));
  if (webDirectory) {
    app.get('/', (_req, res) => res.redirect('/nido-finanzas/'));
    app.use('/nido-finanzas', express.static(resolve(webDirectory), { index: 'index.html', maxAge: 0, setHeaders: res => res.set('Cache-Control', 'no-cache') }));
  }
  app.use((_req, res) => res.status(404).json({ error: 'NOT_FOUND' }));
  app.use((err, _req, res, _next) => {
    if (err instanceof ApiError) return res.status(err.status).json({ error: err.code, message: err.message });
    if (err.code === '23505') return res.status(409).json({ error: 'ALREADY_EXISTS', message: err.constraint === 'users_email_unique' ? 'Ese email ya tiene un usuario. Iniciá sesión para continuar.' : 'Ya existe un registro con esos datos.' });
    if (['23503','23514','22P02','22003','22007','22008','23502'].includes(err.code)) return res.status(400).json({ error: 'INVALID_DATA', message: 'Revisá los datos y las cuentas o categorías asociadas.' });
    if (err.type === 'entity.parse.failed') return res.status(400).json({ error: 'INVALID_JSON', message: 'La solicitud no es válida.' });
    if (err.type === 'entity.too.large') return res.status(413).json({ error: 'BODY_TOO_LARGE', message: 'La solicitud es demasiado grande.' });
    console.error('Nido request failed:', err.code ?? err.name);
    res.status(500).json({ error: 'INTERNAL_ERROR', message: 'No pudimos completar la operación. Intentá nuevamente.' });
  });
  return app;
}
