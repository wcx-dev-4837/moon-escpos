import { render } from './bridge.mjs';
import { amounts, runRetail } from './retail.mjs';
import { listProducts, productKey } from './catalog.mjs';
import { createId, prepareOrder, orderKey, sameOrder, validRecord } from './history.mjs';
import { localTime, movement, csv } from './reconcile.mjs';
import { commit, parseCollection, requireSettled, validTimestamp, writeCollection } from './storage.mjs';

export const memberKey = 'moon-escpos.members.v1';
export const transactionKey = 'moon-escpos.transactions.v1';
const text = (s, max) => typeof s === 'string' && s.trim() === s && s.length > 0 &&
  s.length <= max && !/[\x00-\x1f\x7f]/.test(s);
const only = (obj, fields) => Object.keys(obj).every(k => fields.includes(k));

function read(storage, key, check) {
  const raw = storage.getItem(key);
  let rows;
  try {
    rows = parseCollection(raw);
  } catch {
    throw new Error('本地数据损坏，请检查备份');
  }
  check(rows);
  return rows;
}

export function checkMembers(rows) {
  if (!Array.isArray(rows)) throw new Error('会员列表无效');
  if (rows.some(m => !m || !only(m, ['id', 'name', 'phone', 'code']))) throw new Error('会员资料无效');
  runRetail('members', rows);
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
  writeCollection(storage, memberKey, JSON.stringify(list));
  return m;
}

export function deleteMember(storage, original) {
  writeCollection(storage, memberKey, JSON.stringify(withoutOriginal(storage, original)));
}

// An order number identifies one business event per store and receipt type.
// Printer settings, history IDs and the operator may change on a reprint.
function identity({ template, order }) {
  return JSON.stringify([order.store_name.trim(), template, order.order_no.trim()]);
}

function checkRows(rows, validateReceipt) {
  if (!Array.isArray(rows)) throw new Error('成交流水无效');
  const ids = new Map(), events = new Map();
  for (const [index, row] of rows.entries()) {
    if (!validRecord(row) || row.template === 'zreport' || !text(row.id, 80) ||
        !only(row, ['id', 'savedAt', 'template', 'paper', 'withLogo', 'beep', 'order', 'memberId', 'changes']) ||
        (row.memberId !== '' && !text(row.memberId, 80)) || !Array.isArray(row.changes) ||
        row.changes.some(c => !c || !only(c, ['sku', 'before', 'after']) || !text(c.sku, 64) ||
          ![c.before, c.after].every(n => Number.isInteger(n) && n >= 0 && n <= 2147483647)) ||
        (validateReceipt && !runRetail('canPrint', [row.template, row.paper, row.order]))) {
      const number = row?.order?.order_no;
      const ref = typeof number === 'string' && text(number.trim(), 100) ? ' · 单号 ' + number.trim() + ' ' : '';
      const reason = row && !validTimestamp(row.savedAt) ? '保存时间无效，请核对本地日期' : '格式异常';
      throw new Error('第 ' + (index + 1) + ' 笔成交流水' + ref + reason);
    }
    const event = identity(row);
    const at = first => '第 ' + first + ' 笔和第 ' + (index + 1) + ' 笔流水';
    if (events.has(event)) {
      throw new Error(at(events.get(event)) + ' · ' + row.order.store_name.trim() +
        ' · ' + row.order.order_no.trim() + ' 单号重复');
    }
    if (ids.has(row.id)) throw new Error(at(ids.get(row.id)) + '记录编号重复');
    ids.set(row.id, index + 1);
    events.set(event, index + 1);
  }
}

export function reviewTransactions(rows) {
  checkRows(rows, true);
  return runRetail('refundAudit', rows);
}

export function checkTransactions(rows, imported = false) {
  checkRows(rows, imported);
  if (imported) runRetail('ledger', rows);
}

export function transactions(storage) {
  return read(storage, transactionKey, checkTransactions);
}

// Price and enforce refund ceilings against this store and original receipt only.
function relatedRows(ledger, order, sale) {
  const number = (sale ? order.order_no : order.original_order_no).trim();
  return ledger.filter(({ order: data, template }) =>
    data.store_name.trim() === order.store_name.trim() &&
    (template === 'sale' ? data.order_no : data.original_order_no).trim() === number);
}

function refundSource(ledger, order) {
  const related = relatedRows(ledger, order, false);
  const sale = related.find(r => r.template === 'sale');
  if (!sale) throw new Error('未找到同店原销售流水，请核对原订单编号');
  const prior = related.filter(r => r.template === 'return').flatMap(r => r.order.returned_items);
  return { sale: sale.order, prior };
}

export function priceReturn(storage, order) {
  const { sale, prior } = refundSource(transactions(storage), order);
  return runRetail('priceReturn', [sale, prior, order.returned_items]);
}

// Only the display groups quantities here. MoonBit prices the actual lines,
// including mixed prices for the same SKU and split cents after discounts.
export function returnChoices(storage, order) {
  if (!order.store_name.trim() || !order.original_order_no.trim()) {
    throw new Error('请先填写门店名称和原订单编号');
  }
  requireSettled(storage);
  const raw = storage.getItem(transactionKey);
  const ledger = read({ getItem: () => raw }, transactionKey, reviewTransactions);
  const { sale, prior } = refundSource(ledger, order);
  const bySku = new Map();
  for (const [index, item] of sale.items.entries()) {
    const key = item.sku.trim().toLowerCase();
    if (!bySku.has(key)) bySku.set(key, { sku: item.sku, sold: 0n, returned: 0n, rows: [] });
    const line = bySku.get(key);
    line.sold += BigInt(item.qty);
    line.rows.push({ item, number: index + 1 });
  }
  for (const item of prior) bySku.get(item.sku.trim().toLowerCase()).returned += BigInt(item.qty);
  const lines = [...bySku.values()];
  for (const line of lines) line.remaining = line.sold - line.returned;
  function quote(quantities) {
    requireSettled(storage);
    if (storage.getItem(transactionKey) !== raw || order.store_name.trim() !== sale.store_name.trim() ||
        order.original_order_no.trim() !== sale.order_no.trim()) {
      throw new Error('原单或流水已变化，请关闭后重新选品');
    }
    if (quantities.length !== lines.length ||
        quantities.some(q => !Number.isInteger(q) || q < 0 || q > 2147483647)) {
      throw new Error('请填写 0 至 2147483647 之间的整数数量');
    }
    const requested = lines.flatMap((line, i) => quantities[i] ? [{ ...line.rows[0].item, qty: quantities[i] }] : []);
    const items = runRetail('priceReturn', [sale, prior, requested]);
    const totals = runRetail('amounts', { template: 'return',
      order: { ...order, returned_items: items, exchange_items: [] } });
    return { items, total: BigInt(totals.returned) };
  }
  return { lines: structuredClone(lines), quote };
}

export function previewCheckout(storage, snapshot) {
  requireSettled(storage);
  const record = structuredClone(snapshot);
  const { template, order, paper } = record;
  if (!['sale', 'return'].includes(template) ||
      !validRecord({ ...record, id: 'preview', savedAt: 0 }) ||
      JSON.parse(render(template, paper, JSON.stringify(order))).error) {
    throw new Error('请先填写有效的销售单或退换货单');
  }
  const before = new Map([productKey, transactionKey, memberKey].map(k => [k, storage.getItem(k)]));
  const source = { getItem: k => before.get(k) };
  // Audit the exact snapshot guarded by commit(). Broken rows or deltas must
  // block new writes, but a legacy excess on another sale remains reviewable.
  const ledger = read(source, transactionKey, reviewTransactions);
  if (ledger.some(r => identity(r) === identity(record))) throw new Error('该单号已成交，请勿重复入账');
  const customers = members(source);
  const products = listProducts(source);
  const sale = template === 'sale';
  const related = relatedRows(ledger, order, sale);
  const original = related.find(row => row.template === 'sale') ?? null;
  const { changes, skipped } = runRetail('stock', { products, row: record });
  if (!sale) runRetail('ledger', [...related, { ...record, memberId: original?.memberId ?? '', changes }]);
  const stock = new Map(changes.map(c => [c.sku, c.after]));
  for (const p of products) if (stock.has(p.sku)) p.stock = stock.get(p.sku);
  function apply(memberId = '', time = Date.now()) {
    if (original && memberId && memberId !== original.memberId) throw new Error('会员与原单不一致');
    if (memberId && !customers.some(m => m.id === memberId)) throw new Error('找不到该会员');
    // Stage the normal editable history separately from immutable confirmed events.
    const history = storage.getItem(orderKey);
    const { entry, nextHistory } = prepareOrder(history, record);
    const event = { ...entry, memberId: original?.memberId ?? memberId, savedAt: time, changes };
    checkTransactions([event]);
    // A previously unlinked return may now refer to this newly recorded sale.
    if (sale && related.length) runRetail('ledger', [...related, event]);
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
  const shop = store?.trim(), operator = cashier?.trim();
  const selected = [];
  for (const record of ledger) {
    const order = record.order;
    if ((shop && shop !== order.store_name.trim()) || (operator && operator !== order.cashier.trim()) ||
        (memberId && memberId !== record.memberId)) continue;
    const day = localTime(record.savedAt).slice(0, 10);
    if ((from && day < from) || (to && day > to)) continue;
    selected.push({ ...record, day });
  }
  const result = runRetail('report', selected);
  const moneyMap = pairs => new Map(pairs.map(([key, n]) => [key, BigInt(n)]));
  return {
    sales: result.sales, returns: result.returns, ...amounts(result),
    days: moneyMap(result.days), channels: moneyMap(result.channels),
    products: result.products.map(p => ({ ...p, units: BigInt(p.units), amount: BigInt(p.amount) })),
    rows: selected.map((r, i) => ({ ...movement(r, result.amounts[i]), store: r.order.store_name,
      cashier: r.order.cashier, changes: r.changes })),
  };
}

export function reportCsv(result) {
  return csv(result, '成交时间（本地）');
}
