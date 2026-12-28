import { members, transactions, reviewTransactions, checkMembers, checkTransactions, memberKey, transactionKey } from './store.mjs';
import { commit, parseCollection, pendingKey, requireSettled, validTimestamp } from './storage.mjs';
import { isStrictJson, render } from './bridge.mjs';
import { productKey, validProducts, listProducts } from './catalog.mjs';
import { orderKey, orderLimit, listOrders, validRecord, sameSnapshot, sameOrder } from './history.mjs';

const format = 'moon-escpos.backup';
const interruptionFormat = 'moon-escpos.interruption';
const keys = { products: productKey, orders: orderKey, members: memberKey, transactions: transactionKey };
const productFields = ['sku', 'name', 'color', 'size', 'stock', 'barcode', 'unit_price_cents'];
const orderFields = ['id', 'savedAt', 'template', 'paper', 'withLogo', 'beep', 'order'];
const only = (object, fields) => Object.keys(object).every(k => fields.includes(k));

function checkCollection(type, rows) {
  if (!Array.isArray(rows)) throw new Error('备份中的数据列表无效');
  if (type === 'products') {
    if (!validProducts(rows)) throw new Error('商品库数据异常，请检查商品字段以及重复的编号或条码');
    if (rows.some(row => !only(row, productFields))) throw new Error('备份中包含未知商品字段');
    return;
  }
  if (type === 'members') return checkMembers(rows);
  if (type === 'transactions') return checkTransactions(rows, true);
  if (rows.length > orderLimit) throw new Error('备份超出历史订单上限');
  const ids = new Set();
  for (const [i, row] of rows.entries()) {
    if (!validRecord(row) || !only(row, orderFields) || !row.id.trim() ||
        ids.has(row.id) ||
        JSON.parse(render(row.template, row.paper, JSON.stringify(row.order))).error) {
      const reason = row && !validTimestamp(row.savedAt) ? '保存时间无效，请核对本地日期' : '无效或记录编号重复';
      throw new Error('第 ' + (i + 1) + ' 条历史订单' + reason);
    }
    ids.add(row.id);
  }
}

// Check both the multi-key write marker and changes during the read.
function snapshot(storage, interrupted = false) {
  const fields = Object.values(keys);
  for (let attempt = 0; attempt < 3; attempt++) {
    const marker = storage.getItem(pendingKey);
    if (interrupted && marker == null) throw new Error('本机当前没有未完成的写入，请使用普通备份');
    if (!interrupted && marker != null) throw new Error('本地数据尚未写入完成，请核对入账情况后重试');
    const values = new Map(fields.map(k => [k, storage.getItem(k)]));
    if (fields.every(k => values.get(k) === storage.getItem(k)) && storage.getItem(pendingKey) === marker) {
      return { marker, getItem: key => values.get(key) };
    }
    if (interrupted) throw new Error('中断现场已变化，请停止其他页面的操作后重新核对');
  }
  throw new Error('备份期间本地数据持续变化，请稍后重试');
}

// Compare stored records by identity. Differences alone cannot establish
// whether a payment was made or a particular write should be rolled back.
function differences(type, local, reference) {
  const id = row => type === 'products' ? row.sku.toLowerCase() : row.id;
  const keyOf = row => type === 'products' ? row.sku : row.id;
  const remaining = new Map(reference.map(row => [id(row), row]));
  const result = [];
  for (const row of local) {
    const prior = remaining.get(id(row));
    const key = keyOf(row);
    if (!prior) result.push({ key, kind: 'localOnly' });
    else if (!sameOrder(row, prior)) {
      const change = { key, kind: 'changed' };
      if (type === 'products' && row.stock !== prior.stock) {
        change.localStock = row.stock;
        change.referenceStock = prior.stock;
      }
      result.push(change);
    }
    remaining.delete(id(row));
  }
  for (const row of remaining.values()) result.push({ key: keyOf(row), kind: 'referenceOnly' });
  return result;
}

export function captureInterruption(storage, reference = null) {
  const file = reference === null ? null : readBackup(reference);
  if (file && file.version !== 2) throw new Error('对照现场需要完整的 v2 备份');
  const captured = snapshot(storage, true);
  const collections = {};
  for (const [type, key] of Object.entries(keys)) {
    const raw = captured.getItem(key);
    const item = { raw, state: 'missing', count: null, differences: null };
    collections[type] = item;
    if (raw == null) continue;
    let rows;
    try {
      rows = parseCollection(raw);
      checkCollection(type, rows);
    } catch {
      item.state = 'invalid';
      continue;
    }
    item.state = 'valid';
    item.count = rows.length;
    if (file) item.differences = differences(type, rows, file[type]);
  }
  return { format: interruptionFormat, version: 1, exportedAt: Date.now(),
    marker: captured.marker, referenceAt: file?.exportedAt ?? null, collections };
}

export function exportBackup(storage, scope = 'all') {
  const file = { format, version: scope === 'all' ? 2 : 1, exportedAt: Date.now() };
  if (!['all', 'orders', 'products'].includes(scope)) throw new Error('请选择要备份的数据');
  if (scope === 'all') storage = snapshot(storage);
  if (scope !== 'orders') file.products = listProducts(storage);
  if (scope !== 'products') file.orders = listOrders(storage);
  if (scope === 'all') {
    file.members = members(storage);
    file.transactions = transactions(storage);
  }
  for (const type of Object.keys(keys)) {
    if (file[type]) checkCollection(type, file[type]);
  }
  return JSON.stringify(file);
}

const auditFormat = 'moon-escpos.refund-audit';

function auditFile(source, rawTransactions, rows) {
  const { excess, unmatched } = reviewTransactions(rows);
  return { format: auditFormat, version: 1, source, exportedAt: Date.now(),
    rawTransactions, excess, unmatched };
}

// Read the stable string under the same lock as full backup. Parsing and
// formatting can then happen outside the lock without re-reading storage.
export function captureLedger(storage) {
  return snapshot(storage).getItem(transactionKey) ?? '[]';
}

export function reviewCapturedLedger(raw) {
  if (!isStrictJson(raw)) throw new Error('流水 JSON 损坏、包含重复字段或无效整数');
  return auditFile('local', raw, JSON.parse(raw));
}

export function reviewBackupRefunds(raw) {
  const file = readEnvelope(raw);
  if (file.version !== 2) throw new Error('请使用包含成交流水的完整备份');
  // Only copy the transaction collection. The original file stays with the operator.
  return auditFile('backup', JSON.stringify(file.transactions), file.transactions);
}

function readEnvelope(raw) {
  if (!isStrictJson(raw)) throw new Error('JSON 损坏、包含重复字段或无效整数，请重新选择备份文件');
  const file = JSON.parse(raw);
  if (file?.format === interruptionFormat) throw new Error('这是只读中断现场副本，不能用于恢复或退款核对');
  if (file?.format === auditFormat) throw new Error('这是只读退款核对文件，不能用于恢复');
  const fields = file?.version === 2 ? Object.keys(keys) : ['products', 'orders'];
  if (file?.format !== format || ![1, 2].includes(file.version) ||
      !only(file, ['format', 'version', 'exportedAt', ...fields]) ||
      (file.version === 2 && !fields.every(k => k in file)) ||
      !('orders' in file || 'products' in file)) {
    throw new Error('请选择本应用导出的备份文件。单张小票请使用「导入 JSON」。');
  }
  if (!validTimestamp(file.exportedAt)) throw new Error('备份导出时间无效，请核对本地日期');
  return file;
}

function readBackup(raw) {
  const file = readEnvelope(raw);
  for (const type of Object.keys(keys)) {
    if (type in file) checkCollection(type, file[type]);
  }
  return file;
}

// On merge, protect all local records, including older ones at the history limit.
function merge(type, current, incoming, counts) {
  if (type === 'products') {
    const skus = new Set(current.map(p => p.sku.toLowerCase()));
    const codes = new Set(current.map(p => p.barcode));
    const additions = incoming.filter(p =>
      !skus.has(p.sku.toLowerCase()) && !(p.barcode && codes.has(p.barcode)));
    counts.skipped = incoming.length - additions.length;
    return [...current, ...additions];
  }
  if (type === 'members') {
    const ids = new Set(current.map(m => m.id));
    const codes = new Set(current.map(m => m.code.toLowerCase()));
    const phones = new Set(current.map(m => m.phone));
    const additions = incoming.filter(m => !ids.has(m.id) && !codes.has(m.code.toLowerCase()) &&
      !(m.phone && phones.has(m.phone)));
    counts.skipped = incoming.length - additions.length;
    return [...current, ...additions];
  }
  if (type === 'transactions') {
    if (!current.length) return incoming;
    if (incoming.length && !sameOrder(current, incoming)) throw new Error('两份成交流水不同，无法合并。请先备份本机数据，再选择替换。');
    counts.skipped = incoming.length;
    return current;
  }
  const result = [...current];
  for (const order of incoming) {
    if (result.some(row => row.id === order.id || sameSnapshot(row, order))) counts.skipped++;
    else if (result.length >= orderLimit) counts.full++;
    else result.push(order);
  }
  if (current.length && result.length !== current.length) {
    result.sort((a, b) => b.savedAt - a.savedAt);
  }
  return result;
}

export function previewRestore(storage, raw, mode = 'merge') {
  if (!['merge', 'replace'].includes(mode)) throw new Error('请选择恢复方式');
  const file = readBackup(raw);
  const fullReplacement = mode === 'replace' && file.version === 2;
  if (!fullReplacement) requireSettled(storage);
  const marker = fullReplacement ? storage.getItem(pendingKey) : null;
  const changes = [];
  const plan = { exportedAt: file.exportedAt, mode, recovery: marker !== null,
    changed: marker !== null, apply: () => commit(storage, changes, marker) };
  for (const [type, key] of Object.entries(keys)) {
    if (!(type in file)) continue;
    const incoming = file[type];
    const before = storage.getItem(key);
    let current;
    try {
      current = parseCollection(before);
      checkCollection(type, current);
    } catch {
      if (mode !== 'replace') throw new Error('本地数据异常，无法合并。如需从备份恢复，请选择替换。');
      current = null;
    }
    const counts = { before: current?.length ?? null, incoming: incoming.length, skipped: 0, full: 0 };
    const result = mode === 'merge' ? merge(type, current, incoming, counts) : incoming;
    // Never import a new ledger alongside an unrelated local stock or member snapshot.
    if (mode === 'merge' && type === 'transactions' && incoming.length && !current.length &&
        (plan.products.before || plan.members.before)) {
      throw new Error('成交与库存需一起恢复。本机已有商品或会员，请先备份本机数据，再选择替换。');
    }
    const after = JSON.stringify(result);
    const changed = !sameOrder(current, result);
    changes.push({ key, before, after, changed, delta: after.length - (before?.length ?? 0) });
    counts.after = result.length;
    plan[type] = counts;
    plan.changed ||= changed;
  }
  return plan;
}
