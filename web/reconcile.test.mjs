import assert from 'node:assert/strict';
import test from 'node:test';
import { report } from '../_build/site/store.mjs';
import { shifts, settle, csv } from '../_build/site/reconcile.mjs';
import { render } from '../_build/site/bridge.mjs';
import examples from '../_build/site/examples.mjs';
const when = new Date(2026, 11, 9, 0, 2, 1).getTime();
function record(id, template, order = {}, savedAt = when) {
  return { id, savedAt, template, paper: '58mm', order: { ...examples[template], ...order } };
}
const sale = record('s', 'sale');
const refund = record('r', 'return', { payment_method: '现金' }, when + 3600000);

test('local dates, shop and cashier separate shifts, never count saved summaries', () => {
  const groups = shifts([refund, sale, record('y', 'sale', {}, when - 180000),
    record('z', 'zreport'), record('s2', 'sale', { store_name: '二店' }),
    record('s3', 'sale', { cashier: '阿叶' })]);
  assert.equal(groups.length, 4);
  const shift = groups.find(g => g.day === '2026-12-09' && g.store === '月光服饰' && g.cashier === '小月');
  assert.deepEqual(shift.records.map(r => r.id), ['s', 'r']);
  assert.equal(groups.at(-1).day, '2026-12-08');
});

test('selected receipts become editable report rows and signed channel totals', () => {
  const selected = structuredClone([sale, refund]);
  const { order, net, channels } = settle(selected);
  assert.equal(net, 20495n);
  assert.deepEqual([...channels], [['微信支付', 20800n], ['现金', -305n]]);
  assert.equal(order.sales[0].time, '2026-12-09 00:02:01');
  assert.equal(order.returns[0].time, '2026-12-09 01:02:01');
  for (const paper of ['58mm', '80mm']) {
    const output = JSON.parse(render('zreport', paper, JSON.stringify(order)));
    assert.match(output.text, /204\.95/);
  }
  order.sales[0].items[0].qty = 5;
  assert.deepEqual(selected, [sale, refund]);
  assert.equal(settle([refund]).net, -305n);
});

test('empty, mixed and duplicate selections cannot be double-counted', () => {
  for (const input of [[], [record('z', 'zreport')], [sale, record('c', 'sale', { cashier: 'B' })],
    [sale, record('s2', 'sale', { discount_cents: 5 })], [sale, { ...sale, paper: '80mm' }]]) {
    assert.throws(() => settle(input));
  }
  const swapped = record('r2', 'return', { order_no: sale.order.order_no, payment_method: '微信支付' });
  assert.equal(settle([sale, swapped]).channels.get('微信支付'), 20495n);
});

test('channel totals ignore pasted padding but CSV retains the original text', () => {
  const padded = '\u3000微信支付\u00a0';
  const other = record('r3', 'return', { payment_method: padded });
  const combined = [sale, other];
  const summary = settle(combined);
  assert.deepEqual([...summary.channels], [['微信支付', 20495n]]);
  assert.deepEqual([...report(combined).channels], [['微信支付', 20495n]]);
  assert.ok(csv(summary).includes('"' + padded + '"'));
  assert.equal(other.order.payment_method, padded);
  const empty = record('blank', 'return', { payment_method: '\uFEFF' });
  assert.throws(() => settle([empty]));
  assert.throws(() => report([empty]));
});

test('a large price times quantity uses exact cents in CSV and summary', () => {
  const line = { ...examples.sale.items[0], qty: 2147483647, unit_price_cents: 2147483647 };
  const summary = settle([record('big', 'sale', { items: [line], discount_cents: 0 })]);
  assert.equal(summary.net, 4611686014132420609n);
  assert.match(csv(summary), /46116860141324206\.09/);
});

test('CSV records discounts, exchanges and net income with BOM and CRLF', () => {
  const output = csv(settle([sale, refund]));
  assert.ok(output.startsWith('\ufeff'));
  const lines = output.trimEnd().split('\r\n');
  assert.equal(lines.length, 3);
  assert.match(lines[1], /POS-20261209-018.*228\.00,20\.00,0\.00,0\.00,208\.00$/);
  assert.match(lines[2], /RT-20261210-003.*POS-20261209-018.*0\.00,0\.00,62\.95,59\.90,-3\.05$/);
});

test('CSV quotes commas and double quotes, and neutralizes formula-like fields', () => {
  const entry = record('bad', 'sale', { order_no: '=1+2', store_name: 'A,"B"',
    payment_method: '  +123', cashier: '@test' });
  const output = csv(settle([entry]));
  for (const value of ['"A,""B"""', '"\'=1+2"', '"\'  +123"', '"\'@test"']) assert.ok(output.includes(value), value);
});

test('CSV protects formula-like text after Unicode spaces and preserves ordinary fields', () => {
  const entry = record('spaces', 'sale', { order_no: '\u2009=1+2', cashier: '\u202f＠test',
    payment_method: '\u2009现金' });
  const output = csv(settle([entry]));
  assert.ok(output.includes('"\'\u2009=1+2"'));
  assert.ok(output.includes('"\'\u202f＠test"'));
  assert.ok(output.includes('"\u2009现金"'));
});

test('a full refund with a differently cased SKU clears both the report and Z-report ranking', () => {
  const line = { ...examples.sale.items[0], sku: 'TS-M' };
  const selected = [
    record('sale', 'sale', { items: [line], discount_cents: 0 }),
    record('refund', 'return', { returned_items: [{ ...line, sku: 'ts-m' }], exchange_items: [] }),
  ];
  assert.equal(report(selected).products[0].units, 0n);
  const { order, net } = settle(selected);
  assert.equal(net, 0n);
  const output = JSON.parse(render('zreport', '58mm', JSON.stringify(order)));
  assert.match(output.text, /热销 SKU/);
  assert.doesNotMatch(output.text, /TS-M\s+x1/i);
});

test('settlement and store agree on trimmed non-ASCII SKU variants', () => {
  const line = { ...examples.sale.items[0], sku: ' ÉTÉ ' };
  const selected = [
    record('sale', 'sale', { items: [line], discount_cents: 0 }),
    record('refund', 'return', { returned_items: [{ ...line, sku: 'été' }], exchange_items: [] }),
  ];
  assert.equal(report(selected).products[0].units, 0n);
  const { order } = settle(selected);
  const output = JSON.parse(render('zreport', '58mm', JSON.stringify(order)));
  assert.match(output.text, /热销 SKU/);
  assert.doesNotMatch(output.text, /été\s+x1/i);
  assert.equal(line.sku, ' ÉTÉ ');
});
