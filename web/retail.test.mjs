import test from 'node:test';
import assert from 'node:assert/strict';
import * as bridge from '../_build/site/bridge.mjs';
import examples from '../_build/site/examples.mjs';
import { report } from '../_build/site/store.mjs';
import { validProducts } from '../_build/site/catalog.mjs';

const product = { sku: 'Été', name: '短袖', color: '蓝', size: 'M', stock: 4,
  unit_price_cents: 100, barcode: '0001' };
const line = { ...examples.sale.items[0], sku: ' ÉTÉ ', qty: 2, unit_price_cents: 100 };
const sale = { template: 'sale', order: { ...examples.sale, items: [line], discount_cents: 0 },
  memberId: 'a', changes: [], savedAt: 0 };
function call(op, data) {
  assert.equal(typeof bridge.retail, 'function', 'the deployed MoonBit module must expose the retail rules');
  return JSON.parse(bridge.retail(op, JSON.stringify(data)));
}

test('stock preview returns the stored SKU, never modifies the source or wraps a large quantity', () => {
  assert.deepEqual(call('stock', { products: [product], row: sale }),
    { changes: [{ sku: 'Été', before: 4, after: 2 }], skipped: [] });
  const huge = { ...line, qty: 2147483647 };
  assert.match(call('stock', { products: [product], row: { ...sale,
    order: { ...sale.order, items: [huge, huge] } } }).error, /库存不足/);
  assert.equal(product.stock, 4);
});

test('catalog rejects malformed stock, duplicate barcodes and Unicode SKU aliases', () => {
  for (const stock of [NaN, 0.5, 2147483648, undefined]) assert.equal(validProducts([{ ...product, stock }]), false);
  const untracked = { ...product, stock: null };
  assert.equal(call('catalog', [untracked]), null);
  assert.deepEqual(call('stock', { products: [untracked], row: sale }), { changes: [], skipped: ['Été'] });
  assert.match(call('catalog', [product, { ...product, sku: 'B' }]).error, /条码/);
  assert.match(call('catalog', [product, { ...product, sku: 'été', barcode: '' }]).error, /编号/);
});

test('member identifiers are separate from phone and case-insensitive member codes', () => {
  const a = { id: '1', code: 'ÉTÉ', name: '甲', phone: '' };
  assert.match(call('members', [a, { ...a, id: '2', code: 'été' }]).error, /会员号/);
  assert.match(call('members', [{ ...a, phone: '+1234' }]).error, /手机/);
});

test('the compiled ledger checker enforces linked refunds independently of row order', () => {
  const ret = { template: 'return', order: { ...examples.return, original_order_no: sale.order.order_no,
    returned_items: [line], exchange_items: [] }, memberId: 'b', changes: [] };
  assert.match(call('ledger', [ret, sale]).error, /会员/);
  ret.memberId = 'a';
  const extra = { ...ret, order: { ...ret.order, order_no: 'R-2' } };
  assert.match(call('ledger', [ret, sale, extra]).error, /可退/);
  assert.match(call('ledger', [{ ...sale, changes: [{ sku: 'été', before: 4, after: 3 }] }]).error, /库存/);
});

test('report transports exact decimal cents and preserves first labels for Unicode SKUs', () => {
  const huge = { ...line, qty: 2147483647, unit_price_cents: 2147483647 };
  const event = { ...sale, day: '2026-12-01', order: { ...sale.order, payment_method: '__proto__',
    items: [huge, { ...line, sku: 'été' }] } };
  assert.equal(call('report', [event]).net, '4611686014132420809');
  const totals = report([event]);
  assert.equal(totals.channels.get('__proto__'), 4611686014132420809n);
  assert.equal(totals.products.length, 1);
  assert.equal(totals.products[0].units, 2147483649n);
  assert.equal(totals.products[0].sku, line.sku);
});
