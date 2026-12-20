import { render } from './bridge.mjs';

const pad = value => String(value).padStart(2, '0');

function localTime(timestamp) {
  const d = new Date(timestamp);
  if (!Number.isFinite(d.getTime())) throw new Error('历史订单保存时间无效');
  return [d.getFullYear(), pad(d.getMonth() + 1), pad(d.getDate())].join('-') + ' ' +
    [d.getHours(), d.getMinutes(), d.getSeconds()].map(pad).join(':');
}

// Receipts have no payment timestamp. Group only by the local save time.
export function shifts(records) {
  const groups = new Map();
  for (const row of records) {
    if (row.template !== 'sale' && row.template !== 'return') continue;
    const day = localTime(row.savedAt).slice(0, 10);
    const { store_name: store, cashier } = row.order;
    const key = JSON.stringify([day, store, cashier]);
    if (!groups.has(key)) groups.set(key, { day, store, cashier, records: [] });
    groups.get(key).records.push(row);
  }
  for (const group of groups.values()) group.records.sort((a, b) => a.savedAt - b.savedAt);
  return [...groups.values()].sort((a, b) => b.day.localeCompare(a.day));
}

function subtotal(items) {
  return items.reduce((sum, item) => sum + BigInt(item.unit_price_cents) * BigInt(item.qty), 0n);
}

export function movement(record) {
  const data = record.order;
  const sale = record.template === 'sale';
  const gross = sale ? subtotal(data.items) : 0n;
  const discount = sale ? BigInt(data.discount_cents) : 0n;
  const returned = sale ? 0n : subtotal(data.returned_items);
  const exchanged = sale ? 0n : subtotal(data.exchange_items);
  return {
    time: localTime(record.savedAt), sale, number: data.order_no, original: data.original_order_no ?? '',
    method: data.payment_method, gross, discount, returned, exchanged,
    net: gross - discount - returned + exchanged,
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
    channels.set(row.method, (channels.get(row.method) ?? 0n) + row.net);
    rows.push(row);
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

function quote(value) {
  // Spreadsheet programs can evaluate formulas even inside quoted CSV fields.
  const safe = /^[\s\u0000-\u001f]*[=+@\-＝＋＠－]/u.test(value) ? "'" + value : value;
  return '"' + safe.replaceAll('"', '""') + '"';
}

export function csv({ order, rows }, timestamp = '保存时间（本地）') {
  const lines = [timestamp + ',门店,收银员,类型,单号,原单号,支付方式,销售额（元）,优惠（元）,退回（元）,换入（元）,净额（元）'];
  for (const row of rows) {
    const text = [row.time, row.store ?? order.store_name, row.cashier ?? order.cashier, row.sale ? '销售' : '退换货',
      row.number, row.original, row.method];
    const amounts = [row.gross, row.discount, row.returned, row.exchanged, row.net];
    lines.push([...text.map(quote), ...amounts.map(money)].join(','));
  }
  return '\ufeff' + lines.join('\r\n') + '\r\n';
}
