import { Router } from 'express';
import { randomUUID } from 'node:crypto';
import { check, text, transaction, uuid } from './errors.js';
import { requireMember } from './families.js';
import { tokenHash } from './security.js';

export const columns = {
  accounts: ['name', 'kind', 'opening_cents', 'currency'],
  categories: ['name', 'kind', 'parent_id'],
  movements: ['kind', 'amount_cents', 'occurred_on', 'account_id', 'target_account_id', 'category_id', 'recurring_id', 'description', 'source_type', 'source_id'],
  budgets: ['category_id', 'month', 'limit_cents'],
  recurring: ['name', 'amount_cents', 'account_id', 'category_id', 'frequency', 'next_due'],
  installments: ['name', 'account_id', 'category_id', 'total_cents', 'count', 'paid_count', 'first_due'],
  debts: ['name', 'direction', 'amount_cents', 'settled_cents', 'due_on'],
  goals: ['name', 'account_id', 'target_cents', 'saved_cents', 'due_on'],
};
const collections = Object.keys(columns);
function normalize(row) {
  for (const key of Object.keys(row)) {
    if (key.endsWith('_cents')) row[key] = Number(row[key]);
    if (row[key] instanceof Date) row[key] = row[key].toISOString().slice(0, ['occurred_on','next_due','first_due','due_on'].includes(key) ? 10 : 24);
  }
  return row;
}
const today = () => new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Argentina/Buenos_Aires' }).format(new Date());
function amount(value, positive = true) { check(Number.isSafeInteger(value) && Math.abs(value) <= 1e12 && (!positive || value > 0), 'El importe debe ser válido y expresado en centavos.'); }
function validDate(value) {
  check(typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && !Number.isNaN(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value, 'Ingresá una fecha válida.');
}
function nextDate(value, frequency) {
  const d = new Date(`${value}T12:00:00Z`), day = d.getUTCDate();
  if (frequency === 'daily' || frequency === 'weekly') d.setUTCDate(day + (frequency === 'daily' ? 1 : 7));
  else {
    d.setUTCDate(1); d.setUTCMonth(d.getUTCMonth() + (frequency === 'monthly' ? 1 : 12));
    const last = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0)).getUTCDate();
    d.setUTCDate(Math.min(day, last));
  }
  return d.toISOString().slice(0, 10);
}
export function financeRoutes(pool) {
  const router = Router();
  router.get('/households/:householdId/finance', async (req, res) => {
    uuid(req.params.householdId);
    const snapshot = await transaction(pool, async db => {
      // Read and membership changes share the family lock: no mixed snapshots.
      await db.query('SELECT id FROM households WHERE id=$1 FOR UPDATE', [req.params.householdId]);
      await requireMember(db, req.params.householdId, req.userId);
      const repo = new FinanceStore(db, req.params.householdId);
      return repo.load();
    });
    res.json(snapshot);
  });
  router.post('/households/:householdId/commands', async (req, res) => {
    const h = uuid(req.params.householdId), requestId = uuid(req.body.request_id);
    await transaction(pool, async db => {
      await db.query('SELECT id FROM households WHERE id=$1 FOR UPDATE', [h]);
      await requireMember(db, h, req.userId, true);
      const payloadHash = tokenHash(JSON.stringify(req.body));
      const prior = (await db.query('SELECT user_id,payload_hash FROM household_commands WHERE household_id=$1 AND request_id=$2', [h, requestId])).rows[0];
      if (prior) { check(prior.user_id === req.userId && prior.payload_hash === payloadHash, 'El identificador de operación ya se usó con otros datos.', 409, 'COMMAND_CONFLICT'); return; }
      const repo = new FinanceStore(db, h), body = req.body;
      switch (body.action) {
        case 'save': await repo.save(body.collection, body.values, body.id); break;
        case 'remove': await repo.remove(body.collection, uuid(body.id)); break;
        case 'pay_recurring': await repo.payRecurring(uuid(body.id)); break;
        case 'pay_installment': await repo.payInstallment(uuid(body.id)); break;
        case 'settle_debt': await repo.settleDebt(uuid(body.id), uuid(body.account_id), body.amount_cents); break;
        case 'contribute': await repo.contribute(uuid(body.id), uuid(body.account_id), body.amount_cents); break;
        default: check(false, 'La operación no está disponible.');
      }
      await db.query('INSERT INTO household_commands(household_id,request_id,user_id,payload_hash) VALUES($1,$2,$3,$4)', [h, requestId, req.userId,payloadHash]);
      await db.query('UPDATE households SET revision=revision+1,updated_at=now() WHERE id=$1', [h]);
    });
    res.status(204).end();
  });
  return router;
}
class FinanceStore {
  constructor(db, householdId) { this.db = db; this.h = householdId; }
  table(c) { check(Object.hasOwn(columns, c), 'La colección no es válida.'); }
  async rows(c) { this.table(c); return (await this.db.query(`SELECT * FROM ${c} WHERE household_id=$1 AND deleted_at IS NULL ORDER BY id`, [this.h])).rows; }
  async find(c, id) {
    this.table(c); uuid(id);
    const row = (await this.db.query(`SELECT * FROM ${c} WHERE id=$1 AND household_id=$2 AND deleted_at IS NULL`, [id, this.h])).rows[0];
    check(row, 'El registro ya no está disponible en esta familia.', 404, 'NOT_FOUND');
    // pg returns BIGINT as strings; only bounded cent values are accepted on writes.
    return normalize(row);
  }
  async load() {
    const data = {};
    for (const c of collections) {
      data[c] = (await this.rows(c)).map(normalize);
    }
    return data;
  }
  async save(c, values, id, internal = false) {
    this.table(c);
    check(values && typeof values === 'object' && !Array.isArray(values) && Object.keys(values).length > 0 && Object.keys(values).every(k => columns[c].includes(k)), 'Hay campos inválidos.');
    if (!internal) check(!['paid_count', 'settled_cents', 'saved_cents', 'source_type', 'source_id'].some(k => Object.hasOwn(values, k)), 'Los pagos y aportes se registran con su acción correspondiente.');
    const old = id ? await this.find(c, uuid(id)) : null;
    const defaults = c === 'accounts' ? { currency: 'ARS' } : c === 'movements' ? { description: '', target_account_id: null, category_id: null, recurring_id: null, source_type: null, source_id: null } : c === 'installments' ? { paid_count: 0 } : c === 'debts' ? { settled_cents: 0 } : c === 'goals' ? { saved_cents: 0 } : c === 'categories' ? { parent_id: null } : {};
    const data = { ...defaults, ...old, ...values, id: old?.id ?? randomUUID() };
    for (const key of columns[c]) {
      if (key.endsWith('_cents')) amount(data[key], key !== 'opening_cents' && !['settled_cents', 'saved_cents'].includes(key));
      if (key.endsWith('_id') && data[key] != null) uuid(data[key]);
      if (['occurred_on', 'next_due', 'first_due', 'due_on'].includes(key)) validDate(data[key]);
    }
    if (Object.hasOwn(data, 'name')) data.name = text(data.name, 'Nombre', 120);
    if (c === 'accounts') {
      check(['cash', 'bank', 'wallet', 'credit', 'savings', 'other'].includes(data.kind) && data.currency === 'ARS', 'Elegí un tipo de cuenta válido en ARS.');
    }
    for (const field of ['account_id', 'target_account_id']) if (data[field]) await this.find('accounts', data[field]);
    if (data.category_id) {
      const category = await this.find('categories', data.category_id);
      check(category.kind === (c === 'movements' ? data.kind : 'expense'), 'La categoría no coincide con el tipo de operación.');
    }
    if (c === 'movements') {
      check(['income', 'expense', 'transfer'].includes(data.kind), 'Elegí el tipo de movimiento.');
      check(typeof data.description === 'string' && data.description.length <= 500, 'Las notas pueden tener hasta 500 caracteres.');
      if (data.kind === 'transfer') check(data.target_account_id && data.target_account_id !== data.account_id && !data.category_id, 'La transferencia requiere dos cuentas diferentes y no lleva categoría.');
      else check(data.category_id && !data.target_account_id, 'Elegí una categoría y una sola cuenta.');
      if (data.recurring_id) await this.find('recurring', data.recurring_id);
      if (old?.source_type) check(columns[c].filter(k => k !== 'description').every(k => old[k] === data[k]), 'Solo podés editar las notas de un pago o aporte registrado.');
      if (data.source_type) await this.find(data.source_type, data.source_id);
    }
    if (c === 'categories') {
      check(['income', 'expense'].includes(data.kind), 'Elegí ingreso o gasto.');
      if (data.parent_id) {
        const parent = await this.find(c, data.parent_id);
        check(parent.kind === data.kind, 'La subcategoría debe tener el mismo tipo.');
        const seen = new Set([data.id]); let cursor = parent;
        while (cursor) { check(!seen.has(cursor.id), 'La categoría no puede depender de sí misma.'); seen.add(cursor.id); cursor = cursor.parent_id ? await this.find(c, cursor.parent_id) : null; }
      }
      if (old && old.kind !== data.kind) {
        for (const other of ['movements', 'budgets', 'recurring', 'installments']) check(!(await this.rows(other)).some(r => r.category_id === data.id), 'La categoría está en uso.');
        check(!(await this.rows(c)).some(r => r.parent_id === data.id), 'Primero modificá las subcategorías.');
      }
    }
    if (c === 'budgets') check(typeof data.month === 'string' && /^\d{4}-(0[1-9]|1[0-2])$/.test(data.month), 'El mes no es válido.');
    if (c === 'recurring') check(['daily', 'weekly', 'monthly', 'yearly'].includes(data.frequency), 'La frecuencia no es válida.');
    if (c === 'installments') {
      check(Number.isInteger(data.count) && data.count >= 1 && data.count <= 120 && data.total_cents >= data.count, 'Elegí entre 1 y 120 cuotas con al menos un centavo por cuota.');
      check((await this.find('accounts', data.account_id)).kind === 'credit', 'Elegí una tarjeta de crédito.');
      if (old?.paid_count > 0) check(['total_cents', 'count', 'first_due', 'account_id', 'category_id'].every(k => old[k] === data[k]), 'Una compra con cuotas registradas solo permite editar su nombre.');
    }
    if (c === 'debts') {
      check(['owe', 'owed'].includes(data.direction) && data.settled_cents >= 0 && data.settled_cents <= data.amount_cents, 'El importe de la deuda no puede ser menor a lo ya pagado.');
      if (old?.settled_cents > 0) check(old.direction === data.direction, 'Una deuda con pagos debe conservar su tipo.');
    }
    if (c === 'goals') {
      check(data.saved_cents >= 0 && (await this.find('accounts', data.account_id)).kind === 'savings', 'La meta requiere una cuenta de ahorros.');
      if (old?.saved_cents > 0) check(old.account_id === data.account_id, 'La meta con aportes debe conservar su cuenta.');
    }
    const keys = columns[c];
    if (old) await this.db.query(`UPDATE ${c} SET ${keys.map((k, i) => `${k}=$${i + 1}`).join(',')},updated_at=now(),revision=revision+1 WHERE id=$${keys.length + 1} AND household_id=$${keys.length + 2}`, [...keys.map(k => data[k] ?? null), data.id, this.h]);
    else await this.db.query(`INSERT INTO ${c} (id,household_id,${keys.join(',')},updated_at) VALUES (${Array.from({ length: keys.length + 2 }, (_, i) => `$${i + 1}`).join(',')},now())`, [data.id, this.h, ...keys.map(k => data[k] ?? null)]);
    return data.id;
  }
  async remove(c, id) {
    const row = await this.find(c, id);
    check(c !== 'movements' || !row.source_type, 'Un pago o aporte registrado no se puede eliminar en esta versión.');
    const checks = c === 'accounts' ? { movements: ['account_id', 'target_account_id'], recurring: ['account_id'], installments: ['account_id'], goals: ['account_id'] } : c === 'categories' ? { movements: ['category_id'], budgets: ['category_id'], recurring: ['category_id'], installments: ['category_id'], categories: ['parent_id'] } : {};
    for (const [other, fields] of Object.entries(checks)) check(!(await this.rows(other)).some(r => fields.some(f => r[f] === id)), 'Este registro tiene operaciones asociadas.');
    await this.db.query(`UPDATE ${c} SET deleted_at=now(),updated_at=now(),revision=revision+1 WHERE id=$1 AND household_id=$2`, [id, this.h]);
  }
  async payRecurring(id) {
    const r = await this.find('recurring', id);
    await this.save('movements', { kind: 'expense', amount_cents: r.amount_cents, occurred_on: today(), account_id: r.account_id, category_id: r.category_id, description: r.name, recurring_id: id, source_type: 'recurring', source_id: id }, null, true);
    await this.save('recurring', { next_due: nextDate(r.next_due, r.frequency) }, id, true);
  }
  async payInstallment(id) {
    const r = await this.find('installments', id);
    check(r.paid_count < r.count, 'Todas las cuotas ya están registradas.');
    const cents = Math.floor(r.total_cents / r.count) + (r.paid_count < r.total_cents % r.count ? 1 : 0);
    await this.save('movements', { kind: 'expense', amount_cents: cents, occurred_on: today(), account_id: r.account_id, category_id: r.category_id, description: `${r.name} · cuota ${r.paid_count + 1}/${r.count}`, source_type: 'installments', source_id: id }, null, true);
    await this.save('installments', { paid_count: r.paid_count + 1 }, id, true);
  }
  async settleDebt(id, accountId, cents) {
    amount(cents); const r = await this.find('debts', id);
    check(cents <= r.amount_cents - r.settled_cents, 'El importe supera el saldo pendiente.');
    const kind = r.direction === 'owe' ? 'expense' : 'income', name = kind === 'expense' ? 'Pago de deudas' : 'Cobro de deudas';
    let cat = (await this.rows('categories')).find(c => c.kind === kind && c.name === name)?.id;
    if (!cat) cat = await this.save('categories', { kind, name });
    await this.save('movements', { kind, amount_cents: cents, occurred_on: today(), account_id: accountId, category_id: cat, description: `${name} · ${r.name}`, source_type: 'debts', source_id: id }, null, true);
    await this.save('debts', { settled_cents: r.settled_cents + cents }, id, true);
  }
  async contribute(id, accountId, cents) {
    amount(cents); const r = await this.find('goals', id);
    await this.save('movements', { kind: 'transfer', amount_cents: cents, occurred_on: today(), account_id: accountId, target_account_id: r.account_id, description: `Aporte · ${r.name}`, source_type: 'goals', source_id: id }, null, true);
    await this.save('goals', { saved_cents: r.saved_cents + cents }, id, true);
  }
}
