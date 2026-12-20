import { render } from './bridge.mjs';
import { isManualSku, listProducts, productKey } from './catalog.mjs';
import { createId, prepareOrder, orderKey, sameOrder, validRecord } from './history.mjs';
import { movement, csv } from './reconcile.mjs';
import { commit } from './storage.mjs';

export const memberKey = 'moon-escpos.members.v1';
export const transactionKey = 'moon-escpos.transactions.v1';
const keyFor = sku => sku.trim().toLowerCase();
const text = (s, max) => typeof s === 'string' && s.trim() === s && s.length > 0 &&
  s.length <= max && !/[\x00-\x1f\x7f]/.test(s);
const only = (obj, fields) => Object.keys(obj).every(k => fields.includes(k));

function read(storage, key, check) {
  const raw = storage.getItem(key);
  let rows;
  try {
    rows = JSON.parse(raw ?? '[]');
  } catch {
    throw new Error('本地数据损坏，请检查备份');
  }
  check(rows);
  return rows;
}

export function checkMembers(rows) {
  if (!Array.isArray(rows)) throw new Error('会员列表无效');
  const ids = new Set(), codes = new Set(), phones = new Set();
  for (const m of rows) {
    if (!m || !only(m, ['id', 'name', 'phone', 'code']) || !text(m.id, 80) || ids.has(m.id) ||
        !text(m.name, 60)) throw new Error('会员资料无效，请检查姓名和记录编号');
    if (!text(m.code, 40) || codes.has(keyFor(m.code))) throw new Error('会员号无效或重复');
    if (m.phone !== '' && (typeof m.phone !== 'string' || !/^\+?[0-9]{6,20}$/.test(m.phone) ||
        phones.has(m.phone))) throw new Error('手机号格式不正确或已登记');
    ids.add(m.id);
    codes.add(keyFor(m.code));
    phones.add(m.phone);
  }
}

export function members(storage, query = '') {
  const term = query.trim().toLowerCase();
  return read(storage, memberKey, checkMembers).filter(m =>
    [m.name, m.code, m.phone].some(value => value.toLowerCase().includes(term)));
}

function withoutOriginal(storage, original) {
  const list = members(storage);
  if (!original) return list;
  const i = list.findIndex(m => m.id === original.id);
  if (i < 0 || !sameOrder(list[i], original)) throw new Error('会员信息已变化，请重新打开');
  list.splice(i, 1);
  return list;
}

export function saveMember(storage, form, original = null) {
  const list = withoutOriginal(storage, original);
  const m = { id: original?.id ?? createId(), name: form.name.trim(),
    code: form.code.trim(), phone: form.phone.trim() };
  list.unshift(m);
  checkMembers(list);
  storage.setItem(memberKey, JSON.stringify(list));
  return m;
}

export function deleteMember(storage, original) {
  storage.setItem(memberKey, JSON.stringify(withoutOriginal(storage, original)));
}

// An order number identifies one business event per store and receipt type.
// Printer settings, history IDs and the operator may change on a reprint.
function identity({ template, order }) {
  return JSON.stringify([order.store_name.trim(), template, order.order_no.trim()]);
}

export function checkTransactions(rows, imported = false) {
  if (!Array.isArray(rows)) throw new Error('成交流水无效');
  const ids = new Set(), events = new Set();
  for (const row of rows) {
    if (!validRecord(row) || row.template === 'zreport' || !text(row.id, 80) ||
        !only(row, ['id', 'savedAt', 'template', 'paper', 'withLogo', 'beep', 'order', 'memberId', 'changes']) ||
        row.savedAt < 0 || row.savedAt > 8640000000000000 ||
        (row.memberId !== '' && !text(row.memberId, 80)) || !Array.isArray(row.changes) ||
        row.changes.some(c => !c || !only(c, ['sku', 'before', 'after']) || !text(c.sku, 64) ||
          ![c.before, c.after].every(n => Number.isInteger(n) && n >= 0 && n <= 2147483647)) ||
        ids.has(row.id) || events.has(identity(row)) ||
        (imported && JSON.parse(render(row.template, row.paper, JSON.stringify(row.order))).error)) {
      throw new Error('成交流水格式异常或单号重复');
    }
    if (imported) {
      const delta = stockDeltas(row.order, row.template === 'sale');
      for (const c of row.changes) {
        const sku = keyFor(c.sku);
        if (c.after === c.before || delta.get(sku) !== c.after - c.before) {
          throw new Error('库存变化与成交明细不符');
        }
        delta.delete(sku);
      }
    }
    ids.add(row.id);
    events.add(identity(row));
  }
  if (imported) validateRefunds(rows);
}

export function transactions(storage) {
  return read(storage, transactionKey, checkTransactions);
}

function quantities(map, items, sign) {
  for (const item of items) {
    const key = keyFor(item.sku);
    map.set(key, (map.get(key) ?? 0) + sign * item.qty);
  }
}

function saleKey(order, number) {
  return JSON.stringify([order.store_name.trim(), number.trim()]);
}

function remaining(sale) {
  const left = new Map();
  quantities(left, sale.order.items, 1);
  return left;
}

function deductReturn(left, items) {
  for (const item of items) {
    const key = keyFor(item.sku);
    const qty = (left.get(key) ?? 0) - item.qty;
    if (qty < 0) throw new Error('商品 ' + item.sku + ' 超出原单可退数量');
    left.set(key, qty);
  }
}

// A backup can arrive in any order. Never infer membership from a phone
// number or a current profile: deleted members keep their original ledger ID.
function validateRefunds(rows, candidates = rows) {
  const sales = new Map();
  for (const sale of candidates) {
    if (sale.template !== 'sale') continue;
    sales.set(saleKey(sale.order, sale.order.order_no), { sale, left: remaining(sale) });
  }
  for (const { template, order, memberId } of rows) {
    if (template !== 'return') continue;
    const original = sales.get(saleKey(order, order.original_order_no));
    if (!original) continue; // External sales may have no local receipt.
    if (memberId !== original.sale.memberId) throw new Error('退货会员与原单不一致');
    deductReturn(original.left, order.returned_items);
  }
}

function checkReturn(ledger, order) {
  const key = saleKey(order, order.original_order_no);
  const sale = ledger.find(r => r.template === 'sale' && saleKey(r.order, r.order.order_no) === key);
  if (!sale) return null;
  const left = remaining(sale);
  for (const row of ledger) {
    if (row.template === 'return' && saleKey(row.order, row.order.original_order_no) === key) {
      deductReturn(left, row.order.returned_items);
    }
  }
  deductReturn(left, order.returned_items);
  return sale;
}

function stockDeltas(order, sale) {
  const delta = new Map();
  if (sale) quantities(delta, order.items, -1);
  else {
    quantities(delta, order.returned_items, 1);
    quantities(delta, order.exchange_items, -1);
  }
  return delta;
}

function stockPlan(products, order, sale) {
  const delta = stockDeltas(order, sale);
  const index = new Map(products.map(p => [keyFor(p.sku), p]));
  const changes = [], skipped = [];
  for (const [key, amount] of delta) {
    const p = index.get(key);
    if (p && isManualSku(key)) throw new Error(p.sku + ' 与手工商品编号冲突，请先在商品库中改号');
    if (p?.stock == null) {
      skipped.push(p?.sku ?? key);
      continue;
    }
    const after = p.stock + amount;
    if (after < 0) throw new Error(p.sku + ' 库存不足，现有 ' + p.stock + ' 件');
    if (after > 2147483647) throw new Error(p.sku + ' 库存超出上限');
    if (amount) changes.push({ sku: p.sku, before: p.stock, after });
    p.stock = after;
  }
  return { changes, skipped };
}

export function previewCheckout(storage, snapshot) {
  const record = structuredClone(snapshot);
  const { template, order, paper } = record;
  if (!['sale', 'return'].includes(template) ||
      !validRecord({ ...record, id: 'preview', savedAt: 0 }) ||
      JSON.parse(render(template, paper, JSON.stringify(order))).error) {
    throw new Error('请先填写有效的销售单或退换货单');
  }
  const before = new Map([productKey, transactionKey, memberKey].map(k => [k, storage.getItem(k)]));
  const source = { getItem: k => before.get(k) };
  const ledger = transactions(source);
  if (ledger.some(r => identity(r) === identity(record))) throw new Error('该单号已成交，请勿重复入账');
  const customers = members(source);
  const products = listProducts(source);
  const sale = template === 'sale';
  const original = sale ? null : checkReturn(ledger, order);
  const { changes, skipped } = stockPlan(products, order, sale);
  function apply(memberId = '', time = Date.now()) {
    if (original && memberId && memberId !== original.memberId) throw new Error('会员与原单不一致');
    if (memberId && !customers.some(m => m.id === memberId)) throw new Error('找不到该会员');
    // Stage the normal editable history separately from immutable confirmed events.
    const history = storage.getItem(orderKey);
    const { entry, nextHistory } = prepareOrder(history, record);
    const event = { ...entry, memberId: original?.memberId ?? memberId, savedAt: time, changes };
    checkTransactions([event]);
    // A previously unlinked return may now refer to this newly recorded sale.
    if (sale) validateRefunds(ledger, [event]);
    const writes = [];
    function stage(key, old, after) {
      writes.push({ key, before: old, after, changed: old !== after, delta: (after?.length ?? 0) - (old?.length ?? 0) });
    }
    stage(productKey, before.get(productKey), changes.length ? JSON.stringify(products) : before.get(productKey));
    stage(memberKey, before.get(memberKey), before.get(memberKey));
    stage(orderKey, history, nextHistory);
    stage(transactionKey, before.get(transactionKey), JSON.stringify([event, ...ledger]));
    commit(storage, writes);
    return event;
  }
  const preview = structuredClone({ changes, skipped, customers, original });
  return { ...preview, net: movement({ ...record, savedAt: 0 }).net, apply };
}

export function report(ledger, { from, to, store, cashier, memberId } = {}) {
  if (from && to && from > to) throw new Error('结束日期不能早于开始日期');
  const result = { sales: 0, returns: 0, gross: 0n, discount: 0n, returned: 0n, exchanged: 0n,
    net: 0n, days: new Map(), channels: new Map(), rows: [] };
  const products = new Map();
  function count(items, sign) {
    for (const line of items) {
      const key = keyFor(line.sku);
      if (!products.has(key)) products.set(key, { sku: line.sku, name: line.name, units: 0n, amount: 0n });
      const p = products.get(key);
      const units = sign * BigInt(line.qty);
      p.units += units;
      p.amount += units * BigInt(line.unit_price_cents);
    }
  }
  for (const record of ledger) {
    const order = record.order;
    if ((store && store !== order.store_name) || (cashier && cashier !== order.cashier) ||
        (memberId && memberId !== record.memberId)) continue;
    const row = movement(record);
    const day = row.time.slice(0, 10);
    if ((from && day < from) || (to && day > to)) continue;
    for (const key of ['gross', 'discount', 'returned', 'exchanged', 'net']) result[key] += row[key];
    result.days.set(day, (result.days.get(day) ?? 0n) + row.net);
    result.channels.set(row.method, (result.channels.get(row.method) ?? 0n) + row.net);
    result.rows.push({ ...row, store: order.store_name, cashier: order.cashier, changes: record.changes });
    if (row.sale) {
      result.sales++;
      count(order.items, 1n);
    } else {
      result.returns++;
      count(order.returned_items, -1n);
      count(order.exchange_items, 1n);
    }
  }
  result.products = [...products.values()].sort((a, b) => Number(b.units - a.units));
  return result;
}

export function reportCsv(result) {
  return csv(result, '成交时间（本地）');
}
