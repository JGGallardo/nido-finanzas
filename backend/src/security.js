import { createHash, randomBytes, scrypt, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
import { ApiError, check } from './errors.js';
const derive = promisify(scrypt);
const parameters = { N: 65536, r: 8, p: 2, maxmem: 96 * 1024 * 1024 };
let hashing = 0;
export const tokenHash = value => createHash('sha256').update(value).digest('hex');
export const newToken = () => randomBytes(32).toString('base64url');
export function validatePassword(password) {
  check(typeof password === 'string' && password.length >= 12 && password.length <= 128, 'Usá una contraseña de entre 12 y 128 caracteres.');
  return password;
}
async function key(password, salt) {
  if (hashing >= 2) throw new ApiError(429, 'AUTH_BUSY', 'Hay varios accesos en curso. Intentá nuevamente en unos segundos.');
  hashing++;
  try { return await derive(password, salt, 64, parameters); } finally { hashing--; }
}
export async function hashPassword(password) {
  validatePassword(password);
  const salt = randomBytes(16).toString('hex');
  return `scrypt-v1:${salt}:${(await key(password, salt)).toString('hex')}`;
}
export async function verifyPassword(password, encoded) {
  const [, salt = '00000000000000000000000000000000', hash] = (encoded ?? '').split(':');
  const actual = await key(password, salt);
  const expected = hash && /^[a-f0-9]{128}$/.test(hash) ? Buffer.from(hash, 'hex') : Buffer.alloc(64);
  return timingSafeEqual(actual, expected) && Boolean(hash);
}
export async function rateLimit(pool, key, max = 20, minutes = 15) {
  const result = await pool.query(`INSERT INTO auth_rate_limits(key,attempts,expires_at)
    VALUES ($1,1,now()+($2 * interval '1 minute')) ON CONFLICT(key) DO UPDATE SET
    attempts=CASE WHEN auth_rate_limits.expires_at < now() THEN 1 ELSE auth_rate_limits.attempts+1 END,
    expires_at=CASE WHEN auth_rate_limits.expires_at < now() THEN EXCLUDED.expires_at ELSE auth_rate_limits.expires_at END RETURNING attempts`, [tokenHash(key), minutes]);
  check(result.rows[0].attempts <= max, 'Demasiados intentos. Esperá unos minutos y volvé a intentar.', 429, 'RATE_LIMITED');
}
