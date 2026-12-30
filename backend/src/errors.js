export class ApiError extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}
export function check(condition, message, status = 400, code = 'VALIDATION_ERROR') {
  if (!condition) throw new ApiError(status, code, message);
}
export const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export function uuid(value) { check(typeof value === 'string' && uuidPattern.test(value), 'El identificador no es válido.'); return value; }
export function text(value, label, max = 80) {
  check(typeof value === 'string' && value.trim().length > 0 && value.trim().length <= max, `${label}: ingresá entre 1 y ${max} caracteres.`);
  return value.trim();
}
export function email(value) {
  const result = text(value, 'Email', 254).toLowerCase();
  check(/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(result), 'Ingresá un email válido.');
  return result;
}
export async function transaction(pool, work) {
  const db = await pool.connect();
  try { await db.query('BEGIN'); const result = await work(db); await db.query('COMMIT'); return result; }
  catch (error) { await db.query('ROLLBACK'); throw error; }
  finally { db.release(); }
}
