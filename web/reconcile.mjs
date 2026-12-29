import { render } from './bridge.mjs';
import { amounts, runRetail } from './retail.mjs';
import { validTimestamp } from './storage.mjs';

const pad = value => String(value).padStart(2, '0');

export function localTime(timestamp) {
  if (!validTimestamp(timestamp)) throw new Error('历史订单保存时间无效，请核对本地日期');
  const d = new Date(timestamp);
  return [d.getFullYear(), pad(d.getMonth() + 1), pad(d.getDate())].join('-') + ' ' +
    [d.getHours(), d.getMinutes(), d.getSeconds()].map(pad).join(':');
}

// Receipts have no payment timestamp. Group only by the local save time.
export function shifts(records) {
  const groups = new Map();
  for (const row of records) {
    if (row.template !== 'sale' && row.template !== 'return') continue;
    const day = localTime(row.savedAt).slice(0, 10);
    const store = row.order.store_name.trim(), cashier = row.order.cashier.trim();
    const key = JSON.stringify([day, store, cashier]);
    if (!groups.has(key)) groups.set(key, { day, store, cashier, records: [] });
    groups.get(key).records.push(row);
  }
  for (const group of groups.values()) group.records.sort((a, b) => a.savedAt - b.savedAt);
  return [...groups.values()].sort((a, b) => b.day.localeCompare(a.day));
}

export function movement(record, totals = runRetail('amounts', record)) {
  const data = record.order;
  return {
    time: localTime(record.savedAt), sale: record.template === 'sale',
    number: data.order_no, original: data.original_order_no ?? '',
    method: data.payment_method, ...amounts(totals),
  };
}

export function settle(records) {
  if (!records.length) throw new Error('请勾选需要对账的订单');
  const groups = shifts(records);
  if (groups.length !== 1 || groups[0].records.length !== records.length) {
    throw new Error('请选择同一天、同一门店和收银员的销售或退换货记录');
  }
  const { store, cashier } = groups[0];
  const order = { store_name: store, cashier, sales: [], returns: [] };
  const channels = new Map();
  const rows = [];
  const seen = new Set();
  // Use the same Unicode case folding as the catalog, keeping the first
  // spelling for display. Never rewrite a source receipt or its saved SKU.
  const labels = new Map();
  function canonicalLine(line) {
    const sku = line.sku.trim();
    const key = sku.toLowerCase();
    if (!labels.has(key)) labels.set(key, sku);
    return { ...line, sku: labels.get(key) };
  }
  let net = 0n;
  for (const record of groups[0].records) {
    const row = movement(record);
    const key = record.template + ':' + row.number.trim();
    if (seen.has(key)) throw new Error('单号「' + row.number + '」重复，请核对并只勾选一个版本');
    seen.add(key);
    const entry = { time: row.time, payment_method: row.method };
    const data = record.order;
    if (row.sale) {
      order.sales.push({ ...entry, items: data.items.map(canonicalLine), discount_cents: data.discount_cents });
    } else {
      order.returns.push({ ...entry, returned_items: data.returned_items.map(canonicalLine),
        exchange_items: data.exchange_items.map(canonicalLine) });
    }
    net += row.net;
    const channel = row.method.trim();
    channels.set(channel, (channels.get(channel) ?? 0n) + row.net);
    // Keep each original spelling in the CSV even when the shift key is trimmed.
    rows.push({ ...row, store: data.store_name, cashier: data.cashier });
  }
  // Use the same domain checks as the receipt editor, before enabling either action.
  if (JSON.parse(render('zreport', '58mm', JSON.stringify(order))).error) {
    throw new Error('无法生成日结单，请核对所选记录的商品、金额和付款方式');
  }
  return { order, net, channels, rows };
}

export function money(cents) {
  const amount = cents < 0n ? -cents : cents;
  return (cents < 0n ? '-' : '') + amount / 100n + '.' + pad(amount % 100n);
}

export function csv({ order, rows }, timestamp = '保存时间（本地）') {
  return runRetail('csv', {
    timestamp,
    rows: rows.map(row => ({
      time: row.time,
      store: row.store ?? order.store_name,
      cashier: row.cashier ?? order.cashier,
      is_sale: Boolean(row.sale),
      order_no: row.number,
      original_order_no: row.original,
      payment_method: row.method,
      gross: String(row.gross),
      discount: String(row.discount),
      returned: String(row.returned),
      exchanged: String(row.exchanged),
      net: String(row.net),
    })),
  });
}
