import { render } from './bridge.mjs';
import examples from './examples.mjs';
import { parseCollection, validTimestamp, writeCollection } from './storage.mjs';

const key = 'moon-escpos.orders.v1';
const limit = 100;
export { key as orderKey, limit as orderLimit };

const itemShape = { sku: '', name: '', spec: '', qty: 1, unit_price_cents: 0 };
const arrayShapes = {
  items: itemShape,
  returned_items: itemShape,
  exchange_items: itemShape,
  sales: { time: '', payment_method: '', items: [itemShape], discount_cents: 0 },
  returns: { time: '', payment_method: '', returned_items: [itemShape], exchange_items: [itemShape] },
};

export function createId() {
  return globalThis.crypto?.randomUUID?.() ??
    Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 10);
}

// Only restore editable order data. Always regenerate bytes from the order.
function matches(value, sample, field = '') {
  if (sample === null) {
    return value === null || (typeof value === 'string' && !/[\x00-\x1f\x7f]/.test(value));
  }
  if (Array.isArray(sample)) {
    const elem = sample[0] ?? arrayShapes[field];
    return elem !== undefined && Array.isArray(value) && value.every(item => matches(item, elem));
  }
  if (typeof sample === 'object') {
    return value !== null && typeof value === 'object' && !Array.isArray(value) &&
      Object.keys(value).length === Object.keys(sample).length &&
      Object.keys(sample).every(k => matches(value[k], sample[k], k));
  }
  if (typeof sample === 'number') return Number.isInteger(value) && value >= 0 && value <= 2147483647;
  return typeof value === 'string' && !/[\x00-\x1f\x7f]/.test(value);
}

export function validateOrderData(template, order) {
  if (typeof template !== 'string' || !Object.hasOwn(examples, template)) return false;
  // Shift boundaries may be absent. Keep them absent when rendering and
  // exporting so the ledger continues to follow edits to its transactions.
  if (template === 'zreport' && order && typeof order === 'object') {
    order = { shift_start: '', shift_end: '', ...order };
  }
  return matches(order, examples[template]);
}

export function parseImport(raw, paper = '58mm') {
  const order = JSON.parse(raw);
  if (order && typeof order === 'object' && 'sales' in order && 'returns' in order) {
    for (const field of ['shift_start', 'shift_end']) {
      if (order[field] == null || order[field] === '') delete order[field];
    }
  }
  const template = Object.keys(examples).find(type => validateOrderData(type, order));
  // Pass the original JSON to MoonBit so duplicate keys are still visible.
  if (!template || JSON.parse(render(template, paper, raw)).error) throw new Error('无效的票据数据');
  return { template, order };
}

export function validRecord(record) {
  return record && typeof record.id === 'string' && validTimestamp(record.savedAt) &&
    ['58mm', '80mm'].includes(record.paper) &&
    (record.withLogo === undefined || typeof record.withLogo === 'boolean') &&
    (record.beep === undefined || typeof record.beep === 'boolean') &&
    validateOrderData(record.template, record.order);
}

export function listOrders(storage) {
  return parseOrders(storage.getItem(key));
}

function parseOrders(raw) {
  let records;
  try {
    records = parseCollection(raw);
    if (!Array.isArray(records) || !records.every(validRecord)) throw new Error();
  } catch {
    throw new Error('历史订单格式异常');
  }
  return records;
}

// JSON object field order is immaterial, but the order of receipt lines is not.
export function sameOrder(a, b) {
  if (a === b) return true;
  if (!a || !b || typeof a !== 'object' || typeof b !== 'object') return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const fields = Object.keys(a);
  return fields.length === Object.keys(b).length &&
    fields.every(field => Object.hasOwn(b, field) && sameOrder(a[field], b[field]));
}

export function sameSnapshot(a, b) {
  return a.template === b.template && a.paper === b.paper &&
    Boolean(a.withLogo) === Boolean(b.withLogo) && Boolean(a.beep) === Boolean(b.beep) &&
    sameOrder(a.order, b.order);
}

export function prepareOrder(raw, snapshot) {
  const previous = parseOrders(raw);
  const entry = { ...snapshot, id: createId(), savedAt: Date.now() };
  if (!validRecord(entry)) throw new Error('订单格式异常，无法保存');
  const others = previous.filter(record => !sameSnapshot(record, entry));
  return { entry, nextHistory: JSON.stringify([entry, ...others].slice(0, limit)) };
}

export function saveOrder(storage, snapshot) {
  const { nextHistory } = prepareOrder(storage.getItem(key), snapshot);
  writeCollection(storage, key, nextHistory);
}

export function deleteOrder(storage, id, selected = null) {
  const records = listOrders(storage);
  const matches = records.filter(order => order.id === id);
  if (matches.length !== 1 || (selected && !sameOrder(matches[0], selected))) {
    throw new Error('历史订单已变化或编号重复，请核对后重新选择。');
  }
  writeCollection(storage, key, JSON.stringify(records.filter(order => order.id !== id)));
}
