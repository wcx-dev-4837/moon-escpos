import examples from './examples.mjs';

const key = 'moon-escpos.orders.v1';
const limit = 100;

const itemShape = { sku: '', name: '', spec: '', qty: 1, unit_price_cents: 0 };
const arrayShapes = {
  items: itemShape,
  returned_items: itemShape,
  exchange_items: itemShape,
  sales: { time: '', payment_method: '', items: [itemShape], discount_cents: 0 },
  returns: { time: '', payment_method: '', returned_items: [itemShape], exchange_items: [itemShape] },
};

function createId() {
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
  return typeof template === 'string' && Object.hasOwn(examples, template) &&
    matches(order, examples[template]);
}

export function listOrders(storage) {
  const records = JSON.parse(storage.getItem(key) ?? '[]');
  if (!Array.isArray(records) || !records.every(record =>
    record && typeof record.id === 'string' && Number.isSafeInteger(record.savedAt) &&
    ['58mm', '80mm'].includes(record.paper) &&
    (record.withLogo === undefined || typeof record.withLogo === 'boolean') &&
    (record.beep === undefined || typeof record.beep === 'boolean') &&
    validateOrderData(record.template, record.order))) {
    throw new Error('历史订单格式异常');
  }
  return records;
}

export function saveOrder(storage, snapshot) {
  const previous = listOrders(storage);
  const entry = { ...snapshot, id: createId(), savedAt: Date.now() };
  const others = previous.filter(record => record.template !== entry.template ||
    record.paper !== entry.paper || Boolean(record.withLogo) !== Boolean(entry.withLogo) ||
    Boolean(record.beep) !== Boolean(entry.beep) ||
    JSON.stringify(record.order) !== JSON.stringify(entry.order));
  storage.setItem(key, JSON.stringify([entry, ...others].slice(0, limit)));
}

export function deleteOrder(storage, id) {
  const remaining = listOrders(storage).filter(order => order.id !== id);
  storage.setItem(key, JSON.stringify(remaining));
}
