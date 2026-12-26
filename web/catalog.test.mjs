import assert from 'node:assert/strict';
import test from 'node:test';
import { scanProduct, listProducts, saveProduct, deleteProduct, addProduct, seedDemoProducts } from '../_build/site/catalog.mjs';
import { render } from '../_build/site/bridge.mjs';
import examples from '../_build/site/examples.mjs';
import { validateOrderData } from '../_build/site/history.mjs';

const form = { sku: ' JK-7 ', name: '牛仔外套', color: '深蓝', size: 'XL',
  price: '129.05', stock: '20', barcode: '0012345678905' };

function memory() {
  const values = new Map();
  return { getItem: key => values.get(key) ?? null, setItem: (key, value) => values.set(key, value) };
}

test('a new catalog starts empty without adding demo products', () => {
  assert.deepEqual(listProducts(memory()), []);
});

test('an unfinished decimal cannot silently become a whole-yuan price', () => {
  const storage = memory();
  assert.throws(() => saveProduct(storage, { ...form, price: '10.' }), /售价/);
  assert.deepEqual(listProducts(storage), []);
  const item = saveProduct(storage, { ...form, price: '10.0' });
  assert.equal(item.unit_price_cents, 1000);
});

test('create, update and delete persist without changing other products', () => {
  const storage = memory();
  const a = saveProduct(storage, form);
  const b = saveProduct(storage, { ...form, sku: 'B', barcode: '', stock: '' });
  assert.equal(b.stock, null);
  assert.deepEqual(listProducts(storage).find(p => p.sku === 'JK-7'), {
    sku: 'JK-7', name: '牛仔外套', color: '深蓝', size: 'XL', unit_price_cents: 12905,
    stock: 20, barcode: '0012345678905',
  });
  const edited = saveProduct(storage, { ...form, sku: 'JK-8', price: '0.29', stock: '0' }, a);
  assert.equal(edited.unit_price_cents, 29);
  assert.equal(edited.stock, 0);
  assert.equal(listProducts(storage).length, 2);
  deleteProduct(storage, edited);
  assert.deepEqual(listProducts(storage), [b]);
});

test('invalid fields, duplicate SKUs or barcodes cannot overwrite existing records', () => {
  const storage = memory();
  const a = saveProduct(storage, form);
  const b = saveProduct(storage, { ...form, sku: 'B', barcode: '' });
  const before = listProducts(storage);
  assert.throws(() => saveProduct(storage, { ...form, sku: 'jk-7', barcode: '' }), /编号/);
  assert.throws(() => saveProduct(storage, { ...form, sku: 'B' }, b), /条码/);
  for (const invalid of [{ sku: ' ' }, { name: '' }, { color: '' }, { size: '' },
    { price: '-1' }, { price: '0.123' }, { price: '21474836.48' }, { stock: '1.5' },
    { stock: '-1' }, { barcode: 'a\nb' }]) {
    assert.throws(() => saveProduct(storage, { ...form, ...invalid }, a));
  }
  assert.deepEqual(listProducts(storage), before);
});

test('search matches variants, SKU, exact leading-zero barcode and multiple terms', () => {
  const storage = memory();
  const a = saveProduct(storage, form);
  saveProduct(storage, { ...form, sku: 'JK-8', color: '浅蓝', barcode: '' });
  for (const query of ['jk-7', '牛仔 深蓝 xl', '0012345678905']) {
    assert.deepEqual(listProducts(storage, query), [a]);
  }
  assert.equal(listProducts(storage, '没有').length, 0);
});

test('pasted Unicode spaces separate search terms without losing the color filter', () => {
  const storage = memory();
  const expected = saveProduct(storage, form);
  saveProduct(storage, { ...form, sku: 'JK-8', color: '浅蓝', barcode: '' });
  for (const space of ['\u00a0', '\u2009', '\u202f', '\u3000', '\ufeff']) {
    assert.deepEqual(listProducts(storage, '牛仔' + space + '深蓝'), [expected]);
  }
});

test('picking merges identical items but preserves old prices, history schema and totals', () => {
  const storage = memory();
  const old = saveProduct(storage, form);
  const items = [];
  addProduct(items, old);
  addProduct(items, old);
  const current = saveProduct(storage, { ...form, price: '100' }, old);
  addProduct(items, current);
  assert.deepEqual(items, [
    { sku: 'JK-7', name: '牛仔外套', spec: '深蓝/XL', qty: 2, unit_price_cents: 12905 },
    { sku: 'JK-7', name: '牛仔外套', spec: '深蓝/XL', qty: 1, unit_price_cents: 10000 },
  ]);
  const sale = { ...examples.sale, items, discount_cents: 0 };
  assert.ok(validateOrderData('sale', sale));
  assert.match(JSON.parse(render('sale', '58mm', JSON.stringify(sale))).text, /358\.10/);
  assert.equal(listProducts(storage)[0].stock, 20);
  items[1].qty = 2147483647;
  assert.throws(() => addProduct(items, current), /数量/);
  assert.equal(items[1].qty, 2147483647);
});

test('stale edits and malformed local data are never silently overwritten', () => {
  const storage = memory();
  const a = saveProduct(storage, form);
  saveProduct(storage, { ...form, price: '88' }, a);
  assert.throws(() => deleteProduct(storage, a));
  assert.throws(() => saveProduct(storage, form, a));
  assert.equal(listProducts(storage)[0].unit_price_cents, 8800);
  storage.getItem = () => '[{"sku":"X"}]';
  assert.throws(() => saveProduct(storage, form), /数据/);
});

test('seedDemoProducts populates searchable apparel variants only when catalog is empty', () => {
  const storage = memory();
  const seeded = seedDemoProducts(storage);
  assert.equal(seeded.length, 6);
  const matches = listProducts(storage, '牛仔 深蓝 XL');
  assert.equal(matches.length, 1);
  assert.equal(matches[0].sku, 'JK-XL-NVY');
  const items = [];
  addProduct(items, matches[0]);
  const sale = { ...examples.sale, items, discount_cents: 0 };
  assert.ok(validateOrderData('sale', sale));
  assert.match(JSON.parse(render('sale', '58mm', JSON.stringify(sale))).text, /259\.00/);
  assert.throws(() => seedDemoProducts(storage), /已有商品/);
  assert.equal(listProducts(storage).length, 6);
});

test('scanner matches complete barcodes and case-insensitive SKUs, preserving leading zeros', () => {
  const storage = memory();
  const p = saveProduct(storage, form);
  const lines = [];
  for (const code of ['0012345678905', ' jk-7 ']) {
    addProduct(lines, scanProduct(storage, code));
  }
  assert.equal(lines.length, 1);
  assert.equal(lines[0].qty, 2);
  assert.deepEqual(listProducts(storage), [p]);
  for (const value of ['12345678905', '牛仔外套', '', 'JK-']) {
    assert.throws(() => scanProduct(storage, value), /条码/);
  }
});

test('a barcode shared with another product SKU needs manual selection', () => {
  const storage = memory();
  saveProduct(storage, form);
  saveProduct(storage, { ...form, sku: form.barcode, barcode: '' });
  assert.throws(() => scanProduct(storage, form.barcode), /从库选品/);
});

test('manual receipt identifiers cannot be registered as stocked catalog items', () => {
  const storage = memory();
  assert.throws(() => saveProduct(storage, { ...form, sku: '~MANUAL-0123456789abcdef' }), /手工/);
  assert.equal(saveProduct(storage, { ...form, sku: 'ITEM-1' }).sku, 'ITEM-1');
});
