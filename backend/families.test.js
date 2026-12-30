import { test } from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import pg from 'pg';
import { createApp } from './src/app.js';
import { migrate } from './src/migrate.js';
import { rateLimit } from './src/security.js';

test('Family accounts: real SQL, isolation, invitations, permissions, payments and session lifecycle', async t => {
  let pool, engine;
  if (process.env.TEST_DATABASE_URL) pool = new pg.Pool({ connectionString: process.env.TEST_DATABASE_URL });
  else {
    engine = new PGlite(); let queue = Promise.resolve();
    pool = {
      async connect() {
        const previous = queue; let unlock;
        queue = new Promise(resolve => { unlock = resolve; }); await previous;
        return { query: (sql, values) => values ? engine.query(sql, values) : engine.exec(sql).then(results => results.at(-1) ?? { rows: [] }), release: () => unlock() };
      },
      async query(sql, values) { const db = await this.connect(); try { return await db.query(sql, values); } finally { db.release(); } },
    };
  }
  await migrate(pool); await migrate(pool);
  const server = createApp({ pool, secureCookies: false }).listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const origin = `http://127.0.0.1:${server.address().port}`;
  const password = 'Prueba familiar 2026!';
  let owner, outsider, editor, viewer, household;
  async function request(path, { body, token, method = body ? 'POST' : 'GET', headers = {} } = {}) {
    const response = await fetch(`${origin}/api/v1${path}`, { method, headers: { 'Content-Type': 'application/json', 'X-Nido-Request': '1', 'X-Nido-Client': 'native', ...(token ? { Authorization: `Bearer ${token}` } : {}), ...headers }, body: body ? JSON.stringify(body) : undefined });
    return { status: response.status, data: response.status === 204 ? null : await response.json(), headers: response.headers };
  }
  async function register(address, name) {
    const r = await request('/auth/register', { body: { email: address, display_name: 'Persona prueba', password, household_name: name } });
    assert.equal(r.status, 201, JSON.stringify(r.data)); return r.data;
  }
  async function command(action, user = owner, requestId = randomUUID()) {
    return request(`/households/${household}/commands`, { body: { ...action, request_id: requestId }, token: user.access_token });
  }
  async function snapshot(user = owner) {
    const r = await request(`/households/${household}/finance`, { token: user.access_token });
    assert.equal(r.status, 200, JSON.stringify(r.data)); return r.data;
  }
  async function save(collection, values, id) { const r = await command({ action: 'save', collection, values, id }); assert.equal(r.status, 204, JSON.stringify(r.data)); }
  async function invite(address, role) {
    const r = await request(`/households/${household}/invitations`, { body: { email: address, role }, token: owner.access_token });
    assert.equal(r.status, 201, JSON.stringify(r.data)); return r.data;
  }
  try {
    await t.test('register creates an administrator and an empty, separate family', async () => {
      owner = await register('owner@example.test', 'Familia A'); household = owner.selected_household_id;
      assert.equal(owner.households[0].role, 'owner');
      const initial = await snapshot();
      assert.ok(Object.entries(initial).filter(([name]) => name !== 'categories').every(([, rows]) => rows.length === 0));
      assert.ok(initial.categories.some(c => c.kind === 'expense') && initial.categories.some(c => c.kind === 'income'));
      outsider = await register('outsider@example.test', 'Familia B');
      assert.notEqual(outsider.selected_household_id, household);
      const { rows: [stored] } = await pool.query('SELECT password_hash FROM users WHERE id=$1', [owner.user.id]);
      assert.notEqual(stored.password_hash, password); assert.match(stored.password_hash, /^scrypt-v1:/);
    });
    await t.test('duplicate email and incorrect login are rejected', async () => {
      assert.equal((await request('/auth/register', { body: { email: 'OWNER@example.test', display_name: 'Otro', password, household_name: 'Otra' } })).status, 409);
      const bad = await request('/auth/login', { body: { email: 'owner@example.test', password: 'No es correcta!' } });
      const absent = await request('/auth/login', { body: { email: 'absent@example.test', password: 'No es correcta!' } });
      assert.equal(bad.status, 401); assert.deepEqual(bad.data, absent.data);
    });
    await t.test('browser sessions use HttpOnly cookies without exposing bearer tokens; CSRF fails', async () => {
      const r = await request('/auth/login', { body: { email: 'owner@example.test', password }, headers: { 'X-Nido-Client': 'web' } });
      assert.equal(r.status, 200); assert.equal(r.data.access_token, undefined);
      assert.match(r.headers.get('set-cookie'), /HttpOnly/); assert.match(r.headers.get('set-cookie'), /SameSite=Strict/);
      const cookie = r.headers.get('set-cookie').split(';')[0];
      assert.equal((await request('/auth/me', { headers: { Cookie: cookie } })).status, 200);
      assert.equal((await request('/households', { body: { name: 'Ataque' }, headers: { Origin: 'https://untrusted.example', Cookie: cookie } })).status, 403);
      await request('/auth/logout', { body: {}, headers: { Cookie: cookie } });
      assert.equal((await request('/auth/me', { headers: { Cookie: cookie } })).status, 401);
    });
    await t.test('another family cannot see, write or list members', async () => {
      assert.equal((await request(`/households/${household}/finance`, { token: outsider.access_token })).status, 403);
      assert.equal((await command({ action: 'save', collection: 'accounts', values: { name: 'Intrusa', kind: 'cash', opening_cents: 0 } }, outsider)).status, 403);
      assert.equal((await request(`/households/${household}/members`, { token: outsider.access_token })).status, 403);
    });
    await t.test('an invitation is used once and shares the same financial data', async () => {
      const i = await invite('editor@example.test', 'editor');
      assert.equal((await request('/auth/invitation', { body: { token: i.token } })).data.household_name, 'Familia A');
      const r = await request('/auth/join', { body: { token: i.token, email: 'editor@example.test', display_name: 'Editor', password } });
      assert.equal(r.status, 201, JSON.stringify(r.data)); editor = r.data;
      assert.equal((await request('/auth/invitation', { body: { token: i.token } })).status, 400);
      await save('accounts', { name: 'Cuenta compartida', kind: 'bank', opening_cents: 100000, currency: 'ARS' });
      assert.equal((await snapshot(editor)).accounts[0].name, 'Cuenta compartida');
      assert.equal((await command({ action: 'save', collection: 'categories', values: { name: 'Comida', kind: 'expense' } }, editor)).status, 204);
    });
    await t.test('viewer can read but cannot write; editor cannot invite or escalate', async () => {
      const i = await invite('viewer@example.test', 'viewer');
      const r = await request('/auth/join', { body: { token: i.token, email: 'viewer@example.test', display_name: 'Lector', password } });
      assert.equal(r.status, 201); viewer = r.data;
      assert.equal((await snapshot(viewer)).accounts.length, 1);
      assert.equal((await command({ action: 'remove', collection: 'accounts', id: (await snapshot()).accounts[0].id }, viewer)).status, 403);
      assert.equal((await request(`/households/${household}/invitations`, { token: editor.access_token, body: { email: 'other@example.test', role: 'owner' } })).status, 403);
    });
    await t.test('cross-family references and forged payment counters are rejected', async () => {
      assert.equal((await request(`/households/${outsider.selected_household_id}/commands`, { token: outsider.access_token, body: { request_id: randomUUID(), action: 'save', collection: 'accounts', values: { name: 'Cuenta B', kind: 'bank', opening_cents: 0 } } })).status, 204);
      const foreign = (await request(`/households/${outsider.selected_household_id}/finance`, { token: outsider.access_token })).data.accounts[0].id;
      const bad = await command({ action: 'save', collection: 'movements', values: { kind: 'expense', account_id: foreign, category_id: (await snapshot()).categories[0].id, amount_cents: 100, occurred_on: '2026-10-07' } });
      assert.equal(bad.status, 404); assert.equal((await snapshot()).movements.length, 0);
      assert.equal((await command({ action: 'save', collection: 'debts', values: { name: 'Deuda', direction: 'owe', amount_cents: 1000, settled_cents: 999, due_on: '2026-10-20' } })).status, 400);
    });
    await t.test('only the administrator can change permissions; the next request uses the new role', async () => {
      const members = (await request(`/households/${household}/members`, { token: owner.access_token })).data.members;
      const id = members.find(m => m.user_id === viewer.user.id).id;
      assert.equal((await request(`/households/${household}/members/${id}`, { method: 'PATCH', body: {role:'editor'}, token: editor.access_token })).status, 403);
      assert.equal((await request(`/households/${household}/members/${id}`, { method: 'PATCH', body: {role:'editor'}, token: owner.access_token })).status, 204);
      assert.equal((await request('/auth/me', {token: viewer.access_token})).data.households[0].role, 'editor');
      assert.equal((await request(`/households/${household}/members/${id}`, { method: 'PATCH', body: {role:'viewer'}, token: owner.access_token })).status, 204);
      assert.equal((await command({action:'save',collection:'accounts',values:{name:'Prohibida',kind:'cash',opening_cents:0}},viewer)).status,403);
    });
    await t.test('payments are atomic; retries are idempotent and concurrent overpayment fails', async () => {
      await save('accounts', { name: 'Tarjeta', kind: 'credit', opening_cents: 0 });
      let s = await snapshot(); const account = s.accounts.find(a => a.kind === 'credit').id, category = s.categories.find(c => c.kind === 'expense').id;
      await save('installments', { name: 'Compra', account_id: account, category_id: category, total_cents: 1001, count: 3, first_due: '2026-10-20' });
      s = await snapshot(); const id = s.installments[0].id, requestId = randomUUID();
      assert.equal((await command({ action: 'pay_installment', id }, owner, requestId)).status, 204);
      assert.equal((await command({ action: 'pay_installment', id }, owner, requestId)).status, 204);
      assert.equal((await command({ action: 'pay_recurring', id }, owner, requestId)).status, 409);
      s = await snapshot(); assert.equal(s.movements.length, 1); assert.equal(s.movements[0].amount_cents, 334); assert.equal(s.installments[0].paid_count, 1);
      assert.equal((await command({ action: 'remove', collection: 'movements', id: s.movements[0].id })).status, 400);
      await save('debts', { name: 'Reparación', direction: 'owe', amount_cents: 1000, due_on: '2026-10-20' });
      s = await snapshot(); const debt = s.debts[0].id;
      const results = await Promise.all([command({ action: 'settle_debt', id: debt, account_id: account, amount_cents: 600 }), command({ action: 'settle_debt', id: debt, account_id: account, amount_cents: 600 }, editor)]);
      assert.deepEqual(results.map(r => r.status).sort(), [204, 400]);
      assert.equal((await snapshot()).debts[0].settled_cents, 600);
    });
    await t.test('revoked invitations and removed users lose access; administrator cannot be removed', async () => {
      const i = await invite('outsider@example.test', 'editor');
      assert.equal((await request(`/households/${household}/invitations/${i.id}`, { method: 'DELETE', token: owner.access_token })).status, 204);
      assert.equal((await request('/invitations/accept', { body: { token: i.token }, token: outsider.access_token })).status, 400);
      const members = (await request(`/households/${household}/members`, { token: owner.access_token })).data.members;
      const target = members.find(m => m.user_id === editor.user.id).id;
      assert.equal((await request(`/households/${household}/members/${target}`, { method: 'DELETE', token: owner.access_token })).status, 204);
      assert.equal((await request(`/households/${household}/finance`, { token: editor.access_token })).status, 403);
      assert.equal((await request(`/households/${household}/members/${members.find(m => m.role === 'owner').id}`, { method: 'DELETE', token: owner.access_token })).status, 400);
    });
    await t.test('expired sessions and excessive authentication attempts fail closed', async () => {
      await pool.query('UPDATE auth_sessions SET expires_at=now()-interval \'1 second\' WHERE user_id=$1', [viewer.user.id]);
      assert.equal((await request('/auth/me', { token: viewer.access_token })).status, 401);
      await rateLimit(pool, 'test-limit', 1, 1);
      await assert.rejects(() => rateLimit(pool, 'test-limit', 1, 1), error => error.status === 429);
    });
    await t.test('existing users can join another family; invitations are email-bound and expire', async () => {
      const i = await invite('outsider@example.test','viewer');
      assert.equal((await request('/invitations/accept',{body:{token:i.token},token:owner.access_token})).status,403);
      const accepted = await request('/invitations/accept',{body:{token:i.token},token:outsider.access_token});
      assert.equal(accepted.status,200); assert.equal(accepted.data.households.length,2);
      assert.equal((await request('/invitations/accept',{body:{token:i.token},token:outsider.access_token})).status,400);
      const expired = await invite('expired@example.test','viewer');
      await pool.query('UPDATE household_invitations SET expires_at=now()-interval \'1 second\' WHERE id=$1',[expired.id]);
      assert.equal((await request('/auth/invitation',{body:{token:expired.token}})).status,400);
    });
  } finally {
    server.closeAllConnections(); await new Promise(resolve => server.close(resolve));
    if (engine) await engine.close(); else await pool.end();
  }
});
