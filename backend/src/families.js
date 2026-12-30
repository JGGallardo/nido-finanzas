import { Router } from 'express';
import { randomUUID } from 'node:crypto';
import { ApiError, check, email, text, transaction, uuid } from './errors.js';
import { hashPassword, verifyPassword, newToken, tokenHash, rateLimit } from './security.js';

const days = n => new Date(Date.now() + n * 86400000).toISOString();
const now = () => new Date().toISOString();
const publicUser = u => ({ id: u.id, display_name: u.display_name, email: u.email });

export function familyRoutes(pool, { secureCookies, cookieName, appOrigin }) {
  const router = Router();
  const cookieOptions = { httpOnly: true, secure: secureCookies, sameSite: 'strict', path: '/', maxAge: 7 * 86400000 };
  async function issueSession(db, userId, req, res) {
    const token = newToken();
    await db.query('INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,$3)', [tokenHash(token), userId, days(7)]);
    res.cookie(cookieName, token, cookieOptions);
    return req.get('X-Nido-Client') === 'native' ? { access_token: token } : {};
  }
  async function session(db, userId) {
    const { rows: [user] } = await db.query('SELECT id,display_name,email FROM users WHERE id=$1 AND deleted_at IS NULL', [userId]);
    check(user, 'Tu sesión venció. Volvé a ingresar.', 401, 'UNAUTHENTICATED');
    const { rows: households } = await db.query(`SELECT h.id,h.name,h.currency,m.role FROM households h JOIN household_members m ON m.household_id=h.id
      WHERE m.user_id=$1 AND m.deleted_at IS NULL AND h.deleted_at IS NULL ORDER BY h.name,h.id`, [userId]);
    return { user: publicUser(user), households };
  }
  async function createHousehold(db, userId, name) {
    const { rows: [{ count }] } = await db.query('SELECT count(*)::int AS count FROM household_members WHERE user_id=$1 AND deleted_at IS NULL', [userId]);
    check(count < 10, 'Ya participás en el máximo de 10 familias.');
    const id = randomUUID();
    await db.query('INSERT INTO households(id,name,updated_at) VALUES($1,$2,$3)', [id, text(name, 'Nombre de la familia'), now()]);
    await db.query('INSERT INTO household_members(id,household_id,user_id,role,updated_at) VALUES($1,$2,$3,$4,$5)', [randomUUID(), id, userId, 'owner', now()]);
    for (const [kind, labels] of Object.entries({ expense: ['Alimentación','Vivienda','Servicios','Transporte','Salud','Educación','Entretenimiento','Compras','Impuestos','Otros gastos'], income: ['Sueldo','Otros ingresos'] })) {
      for (const label of labels) await db.query('INSERT INTO categories(id,household_id,name,kind,updated_at) VALUES($1,$2,$3,$4,$5)', [randomUUID(),id,label,kind,now()]);
    }
    // Real families start without accounts or movements. These are category templates only.
    return id;
  }
  async function newUser(db, body) {
    const address = email(body.email), name = text(body.display_name, 'Tu nombre');
    const password = await hashPassword(body.password), id = randomUUID();
    await db.query('INSERT INTO users(id,display_name,email,password_hash,updated_at) VALUES($1,$2,$3,$4,$5)', [id, name, address, password, now()]);
    return id;
  }
  async function readInvitation(db, token, lock = false) {
    check(typeof token === 'string' && /^[A-Za-z0-9_-]{43}$/.test(token), 'La invitación no es válida.', 400, 'INVALID_INVITATION');
    const query = `SELECT i.*,h.name AS household_name FROM household_invitations i JOIN households h ON h.id=i.household_id WHERE i.token_hash=$1 AND h.deleted_at IS NULL`;
    let invitation = (await db.query(query, [tokenHash(token)])).rows[0];
    if (lock && invitation) {
      await db.query('SELECT id FROM households WHERE id=$1 FOR UPDATE', [invitation.household_id]);
      invitation = (await db.query(`${query} FOR UPDATE OF i`, [tokenHash(token)])).rows[0];
    }
    check(invitation && !invitation.accepted_at && !invitation.revoked_at && new Date(invitation.expires_at) > new Date(), 'La invitación venció, fue utilizada o se revocó. Pedí una nueva.', 400, 'INVALID_INVITATION');
    return invitation;
  }
  async function accept(db, invitation, userId, address) {
    check(invitation.email === address, 'Esta invitación fue creada para otro email.', 403, 'INVITATION_EMAIL_MISMATCH');
    await db.query('SELECT id FROM households WHERE id=$1 FOR UPDATE', [invitation.household_id]);
    const { rows: [{ count }] } = await db.query('SELECT count(*)::int AS count FROM household_members WHERE household_id=$1 AND deleted_at IS NULL', [invitation.household_id]);
    check(count < 30, 'Esta familia alcanzó el máximo de 30 integrantes.');
    const existing = (await db.query('SELECT id,deleted_at FROM household_members WHERE household_id=$1 AND user_id=$2', [invitation.household_id, userId])).rows[0];
    check(!existing || existing.deleted_at, 'Ya sos integrante de esta familia.');
    if (existing) await db.query('UPDATE household_members SET role=$1,deleted_at=NULL,updated_at=$2,revision=revision+1 WHERE id=$3', [invitation.role, now(), existing.id]);
    else await db.query('INSERT INTO household_members(id,household_id,user_id,role,updated_at) VALUES($1,$2,$3,$4,$5)', [randomUUID(), invitation.household_id, userId, invitation.role, now()]);
    await db.query('UPDATE household_invitations SET accepted_at=now() WHERE id=$1', [invitation.id]);
  }
  router.use(async (req, _res, next) => {
    if (!pool) throw new ApiError(503, 'SERVER_NOT_CONFIGURED', 'El servicio de cuentas todavía no está configurado.');
    if (req.path.startsWith('/auth/') && req.method !== 'GET') await rateLimit(pool, `auth:${req.ip}`, 30, 15);
    next();
  });
  router.post('/auth/register', async (req, res) => {
    await rateLimit(pool, `register:${req.ip}`, 5, 60);
    const result = await transaction(pool, async db => {
      text(req.body.household_name, 'Nombre de la familia');
      const userId = await newUser(db, req.body);
      const householdId = await createHousehold(db, userId, req.body.household_name);
      return { ...await session(db, userId), selected_household_id: householdId, ...await issueSession(db, userId, req, res) };
    });
    res.status(201).json(result);
  });
  router.post('/auth/login', async (req, res) => {
    const address = email(req.body.email);
    check(typeof req.body.password === 'string' && req.body.password.length <= 128, 'Email o contraseña incorrectos.', 401, 'INVALID_CREDENTIALS');
    await rateLimit(pool, `login:${req.ip}:${address}`, 10, 15);
    const { rows: [user] } = await pool.query('SELECT * FROM users WHERE lower(email)=$1 AND deleted_at IS NULL', [address]);
    check(await verifyPassword(req.body.password, user?.password_hash), 'Email o contraseña incorrectos.', 401, 'INVALID_CREDENTIALS');
    const result = await transaction(pool, async db => ({ ...await session(db, user.id), ...await issueSession(db, user.id, req, res) }));
    res.json(result);
  });
  router.post('/auth/invitation', async (req, res) => {
    const i = await readInvitation(pool, req.body.token);
    const [local, domain] = i.email.split('@');
    res.json({ household_name: i.household_name, role: i.role, email_hint: `${local.slice(0, 1)}***@${domain}`, expires_at: i.expires_at });
  });
  router.post('/auth/join', async (req, res) => {
    await rateLimit(pool, `register:${req.ip}`, 5, 60);
    const result = await transaction(pool, async db => {
      const i = await readInvitation(db, req.body.token, true);
      const address = email(req.body.email);
      check(i.email === address, 'Usá el email al que se dirigió la invitación.', 403, 'INVITATION_EMAIL_MISMATCH');
      const userId = await newUser(db, req.body);
      await accept(db, i, userId, address);
      return { ...await session(db, userId), selected_household_id: i.household_id, ...await issueSession(db, userId, req, res) };
    });
    res.status(201).json(result);
  });
  router.use(async (req, _res, next) => {
    const bearer = req.get('Authorization')?.match(/^Bearer ([A-Za-z0-9_-]{43})$/)?.[1];
    const cookie = req.get('Cookie')?.split(';').map(p => p.trim()).find(p => p.startsWith(`${cookieName}=`))?.slice(cookieName.length + 1);
    const token = bearer ?? cookie;
    check(token && /^[A-Za-z0-9_-]{43}$/.test(token), 'Ingresá con tu usuario para continuar.', 401, 'UNAUTHENTICATED');
    const { rows: [auth] } = await pool.query(`UPDATE auth_sessions s SET last_seen_at=now() FROM users u
      WHERE s.token_hash=$1 AND u.id=s.user_id AND u.deleted_at IS NULL AND s.expires_at>now()
      AND s.last_seen_at>now()-interval '12 hours' RETURNING s.user_id`, [tokenHash(token)]);
    check(auth, 'Tu sesión venció. Volvé a ingresar.', 401, 'UNAUTHENTICATED');
    req.userId = auth.user_id; req.sessionHash = tokenHash(token);
    await rateLimit(pool, `user:${req.userId}`, 300, 1);
    next();
  });
  router.get('/auth/me', async (req, res) => res.json(await session(pool, req.userId)));
  router.post('/auth/logout', async (req, res) => {
    await pool.query('DELETE FROM auth_sessions WHERE token_hash=$1', [req.sessionHash]);
    res.clearCookie(cookieName, { ...cookieOptions, maxAge: undefined });
    res.status(204).end();
  });
  router.post('/households', async (req, res) => {
    const result = await transaction(pool, async db => {
      await db.query('SELECT id FROM users WHERE id=$1 FOR UPDATE', [req.userId]);
      const id = await createHousehold(db, req.userId, req.body.name);
      return { ...await session(db, req.userId), selected_household_id: id };
    });
    res.status(201).json(result);
  });
  router.post('/invitations/accept', async (req, res) => {
    const result = await transaction(pool, async db => {
      const i = await readInvitation(db, req.body.token, true);
      const { rows: [user] } = await db.query('SELECT email FROM users WHERE id=$1', [req.userId]);
      await accept(db, i, req.userId, user.email);
      return { ...await session(db, req.userId), selected_household_id: i.household_id };
    });
    res.json(result);
  });
  router.param('householdId', (req, _res, next, id) => { uuid(id); next(); });
  router.get('/households/:householdId/members', async (req, res) => {
    const membership = await requireMember(pool, req.params.householdId, req.userId);
    const { rows: members } = await pool.query(`SELECT m.id,m.user_id,m.role,u.display_name,u.email FROM household_members m JOIN users u ON u.id=m.user_id
      WHERE m.household_id=$1 AND m.deleted_at IS NULL AND u.deleted_at IS NULL ORDER BY m.role,u.display_name`, [req.params.householdId]);
    const invitations = membership.role === 'owner' ? (await pool.query(`SELECT id,email,role,expires_at,accepted_at,revoked_at FROM household_invitations WHERE household_id=$1 ORDER BY created_at DESC LIMIT 100`, [req.params.householdId])).rows : [];
    res.json({ members, invitations });
  });
  router.post('/households/:householdId/invitations', async (req, res) => {
    const result = await transaction(pool, async db => {
      await lockOwner(db, req);
      const address = email(req.body.email), role = req.body.role;
      check(['editor', 'viewer'].includes(role), 'Elegí edición o solo lectura.');
      const { rows } = await db.query(`SELECT m.id FROM household_members m JOIN users u ON u.id=m.user_id WHERE m.household_id=$1 AND lower(u.email)=$2 AND m.deleted_at IS NULL`, [req.params.householdId, address]);
      check(!rows.length, 'Ese usuario ya integra la familia.');
      const { rows: [{ count }] } = await db.query(`SELECT count(*)::int AS count FROM household_invitations WHERE household_id=$1 AND accepted_at IS NULL AND revoked_at IS NULL AND expires_at>now()`, [req.params.householdId]);
      check(count < 30, 'Hay demasiadas invitaciones pendientes. Revocá las que no necesites.');
      const token = newToken(), id = randomUUID();
      await db.query('UPDATE household_invitations SET revoked_at=now() WHERE household_id=$1 AND email=$2 AND accepted_at IS NULL AND revoked_at IS NULL', [req.params.householdId, address]);
      await db.query('INSERT INTO household_invitations(id,household_id,email,role,token_hash,invited_by,expires_at) VALUES($1,$2,$3,$4,$5,$6,$7)', [id, req.params.householdId, address, role, tokenHash(token), req.userId, days(7)]);
      return { id, token, url: `${appOrigin}/nido-finanzas/#/join?token=${encodeURIComponent(token)}`, expires_at: days(7) };
    });
    res.status(201).json(result);
  });
  router.delete('/households/:householdId/invitations/:invitationId', async (req, res) => {
    uuid(req.params.invitationId);
    await transaction(pool, async db => {
      await lockOwner(db, req);
      const result = await db.query('UPDATE household_invitations SET revoked_at=now() WHERE id=$1 AND household_id=$2 AND accepted_at IS NULL RETURNING id', [req.params.invitationId, req.params.householdId]);
      check(result.rows.length, 'La invitación ya no está disponible.', 404, 'NOT_FOUND');
    });
    res.status(204).end();
  });
  router.patch('/households/:householdId/members/:memberId', async (req, res) => {
    uuid(req.params.memberId);
    await transaction(pool, async db => {
      await lockOwner(db, req);
      check(['editor', 'viewer'].includes(req.body.role), 'Elegí edición o solo lectura.');
      const result = await db.query(`UPDATE household_members SET role=$1,updated_at=now(),revision=revision+1 WHERE id=$2 AND household_id=$3 AND role!='owner' AND deleted_at IS NULL RETURNING id`, [req.body.role, req.params.memberId, req.params.householdId]);
      check(result.rows.length, 'El administrador conserva su rol; el integrante puede haber sido quitado.');
    });
    res.status(204).end();
  });
  router.delete('/households/:householdId/members/:memberId', async (req, res) => {
    uuid(req.params.memberId);
    await transaction(pool, async db => {
      await lockOwner(db, req);
      const result = await db.query(`UPDATE household_members SET deleted_at=now(),updated_at=now(),revision=revision+1 WHERE id=$1 AND household_id=$2 AND role!='owner' AND deleted_at IS NULL RETURNING user_id`, [req.params.memberId, req.params.householdId]);
      check(result.rows.length, 'No podés quitar al administrador de la familia.');
      // A revoked invitation cannot silently re-add a removed member.
      await db.query(`UPDATE household_invitations SET revoked_at=now() WHERE household_id=$1 AND email=(SELECT email FROM users WHERE id=$2) AND accepted_at IS NULL`, [req.params.householdId, result.rows[0].user_id]);
    });
    res.status(204).end();
  });
  router.patch('/households/:householdId', async (req, res) => {
    await transaction(pool, async db => {
      await lockOwner(db, req);
      await db.query('UPDATE households SET name=$1,updated_at=now(),revision=revision+1 WHERE id=$2', [text(req.body.name, 'Nombre de la familia'), req.params.householdId]);
    });
    res.json(await session(pool, req.userId));
  });
  return router;
}
export async function requireMember(db, householdId, userId, write = false) {
  const { rows: [member] } = await db.query(`SELECT m.role FROM household_members m JOIN households h ON h.id=m.household_id
    WHERE m.household_id=$1 AND m.user_id=$2 AND m.deleted_at IS NULL AND h.deleted_at IS NULL`, [householdId, userId]);
  check(member, 'No tenés acceso a esta familia.', 403, 'HOUSEHOLD_ACCESS_DENIED');
  check(!write || member.role !== 'viewer', 'Tu permiso es de solo lectura.', 403, 'READ_ONLY');
  return member;
}
async function lockOwner(db, req) {
  await db.query('SELECT id FROM households WHERE id=$1 FOR UPDATE', [req.params.householdId]);
  check((await requireMember(db, req.params.householdId, req.userId)).role === 'owner', 'Solo el administrador puede gestionar la familia.', 403, 'OWNER_REQUIRED');
}
