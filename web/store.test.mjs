import assert from 'node:assert/strict';
import test from 'node:test';
import { pendingKey } from '../_build/site/storage.mjs';
import * as api from '../_build/site/store.mjs';
import { addProduct, saveProduct, deleteProduct, listProducts, seedDemoProducts, productKey } from '../_build/site/catalog.mjs';
import { listOrders, saveOrder, deleteOrder, parseImport } from '../_build/site/history.mjs';
import { exportBackup, previewRestore, reviewBackupRefunds } from '../_build/site/backup.mjs';
import { settle } from '../_build/site/reconcile.mjs';
import examples from '../_build/site/examples.mjs';

const form = { sku: 'Ts-M', name: '白衫', color: '白', size: 'M', barcode: '', stock: '5', price: '12.34' };
const person = { code: '001', name: '小明', phone: '13800138000' };
const day = new Date(2026, 5, 2, 12).getTime();

function memory() {
  const data = new Map();
  return { getItem: key => data.get(key) ?? null, setItem: (k,v) => data.set(k,v),
    removeItem: key => data.delete(key), dump: () => Object.fromEntries(data) };
}

function shop() {
  const db = memory();
  const items = [];
  addProduct(items, saveProduct(db, form));
  saveProduct(db, { ...form, sku: 'XL', size: 'XL', stock: '2' });
  const sale = { template: 'sale', paper: '58mm', order: {
    ...examples.sale, items, discount_cents: 100, order_no: 'S1',
  } };
  const refund = { template: 'return', paper: '80mm', order: { ...examples.return,
    original_order_no: 'S1', returned_items: [{ ...items[0], unit_price_cents: 1134 }], exchange_items: [],
  } };
  return { db, sale, refund };
}
const stocks = db => listProducts(db).map(p => p.stock);
const checkout = (db, record, id = '', time = day) => api.previewCheckout(db, record).apply(id, time);

for (const [action, edit] of [
  ['change stock', ({ db, product }) => saveProduct(db, { ...form, stock: '0' }, product)],
  ['delete product', ({ db, product }) => deleteProduct(db, product)],
  ['edit member', ({ db, member }) => api.saveMember(db, { ...person, name: '乙' }, member)],
  ['delete member', ({ db, member }) => api.deleteMember(db, member)],
  ['save history', ({ db, sale }) => saveOrder(db, sale)],
  ['delete history', ({ db, id }) => deleteOrder(db, id)],
]) {
  test('an interrupted write keeps the previous records readable but blocks ' + action, () => {
    const { db, sale } = shop();
    const member = api.saveMember(db, person);
    const id = checkout(db, sale, member.id).id;
    db.setItem(pendingKey, '1');
    const before = db.dump();
    const [product] = listProducts(db, form.sku);
    assert.equal(product.stock, 4);
    assert.equal(api.members(db)[0].id, member.id);
    assert.equal(listOrders(db)[0].id, id);
    assert.throws(() => edit({ db, product, member, sale, id }), /写入/);
    assert.deepEqual(db.dump(), before);
  });
}

test('demo products cannot overwrite the empty catalog left by a failed restore', () => {
  const db = memory();
  db.setItem(pendingKey, '1');
  assert.throws(() => seedDemoProducts(db), /写入/);
  assert.deepEqual(db.dump(), { [pendingKey]: '1' });
});

test('only confirmed sales decrement stock, grouping repeated SKUs even across paper sizes', () => {
  const { db, sale } = shop();
  sale.order.items.push({ ...sale.order.items[0], sku: 'ts-m', qty: 2 });
  saveOrder(db, sale);
  const before = db.dump();
  const plan = api.previewCheckout(db, sale);
  assert.deepEqual(db.dump(), before);
  assert.deepEqual(plan.changes, [{ sku: 'Ts-M', before: 5, after: 2 }]);
  plan.apply();
  assert.deepEqual(stocks(db), [2, 2]);
  assert.throws(() => plan.apply());
  saveOrder(db, { ...sale, paper: '80mm' });
  for (const row of listOrders(db)) deleteOrder(db, row.id);
  assert.throws(() => checkout(db, { ...sale, paper: '80mm' }), /已成交/);
  assert.equal(api.transactions(db).length, 1);
  assert.deepEqual(stocks(db), [2, 2]);
});

test('insufficient inventory, invalid receipts and shift reports leave all collections untouched', () => {
  const { db, sale } = shop();
  const before = db.dump();
  sale.order.items[0].qty = 6;
  assert.throws(() => checkout(db, sale), /库存不足/);
  sale.order.items[0].qty = 0;
  assert.throws(() => checkout(db, sale));
  assert.throws(() => checkout(db, { template: 'zreport', order: examples.zreport, paper: '58mm' }));
  assert.deepEqual(db.dump(), before);
});

test('unknown and untracked SKUs are disclosed without inventing inventory', () => {
  const { db, sale } = shop();
  saveProduct(db, { ...form, sku: 'manual', stock: '' });
  sale.order.items.push({ ...sale.order.items[0], sku: 'manual' }, { ...sale.order.items[0], sku: 'other' });
  const plan = api.previewCheckout(db, sale);
  assert.deepEqual(plan.skipped, ['manual', 'other']);
  plan.apply();
  assert.deepEqual(stocks(db), [null, 2, 4]);
  assert.equal(listOrders(db).length, 1);
});

test('an exchange restocks sold units and deducts replacements, and prevents over-return', () => {
  const { db, sale, refund } = shop();
  checkout(db, sale);
  addProduct(refund.order.exchange_items, listProducts(db)[0]);
  checkout(db, refund);
  assert.deepEqual(stocks(db), [1, 5]);
  refund.order.order_no = 'RT2';
  assert.throws(() => checkout(db, refund), /可退/);
  assert.deepEqual(stocks(db), [1, 5]);
});

test('a changed catalog invalidates preview and failed multi-key commits roll back', () => {
  const { db, sale } = shop();
  const plan = api.previewCheckout(db, sale);
  saveProduct(db, { ...form, sku: 'new' });
  assert.throws(() => plan.apply(), /变化/);
  const before = db.dump();
  const set = db.setItem;
  let n = 0;
  db.setItem = (key, value) => { if (key !== pendingKey && ++n === 3) throw Error('quota'); set(key, value); };
  assert.throws(() => checkout(db, sale), /写入/);
  assert.deepEqual(db.dump(), before);
});

test('member codes and phones are unique, search preserves zeros, edits keep an immutable identity', () => {
  const db = memory();
  const m = api.saveMember(db, person);
  assert.equal(api.members(db, '001')[0].id, m.id);
  assert.equal(api.members(db, '小明').length, 1);
  assert.throws(() => api.saveMember(db, { ...person, phone: '' }), /会员号/);
  assert.throws(() => api.saveMember(db, { ...person, code: 'abc' }), /手机/);
  assert.throws(() => api.saveMember(db, { ...person, code: 'abc', phone: 'X' }));
  const updated = api.saveMember(db, { ...person, name: '小红', code: 'A7' }, m);
  assert.equal(updated.id, m.id);
  assert.throws(() => api.deleteMember(db, m), /变化/);
  assert.throws(() => api.saveMember(db, { ...person, code: 'a7', phone: '' }), /会员号/);
  api.deleteMember(db, updated);
  assert.equal(api.members(db).length, 0);
});

test('linked returns inherit membership and deletion keeps anonymous turnover without reassigning it', () => {
  const { db, sale, refund } = shop();
  const m = api.saveMember(db, person);
  const second = api.saveMember(db, { code: '2', name: '乙', phone: '' });
  checkout(db, sale, m.id);
  assert.throws(() => checkout(db, refund, second.id), /会员/);
  checkout(db, refund);
  assert.equal(api.report(api.transactions(db), { memberId: m.id }).net, 0n);
  api.deleteMember(db, m);
  const another = api.saveMember(db, person);
  assert.equal(api.report(api.transactions(db), { memberId: another.id }).net, 0n);
  assert.equal(api.transactions(db).length, 2);
  assert.ok(!JSON.stringify(api.transactions(db)).includes(person.phone));
  assert.ok(!JSON.stringify(listOrders(db)).includes(m.id));
});

test('sales report filters by inclusive local day, store and cashier, nets discounts and returns', () => {
  const { db, sale, refund } = shop();
  checkout(db, sale);
  checkout(db, refund, '', day + 86400000);
  sale.order.store_name = '二店';
  sale.order.cashier = '乙';
  checkout(db, sale);
  const rows = api.transactions(db);
  const result = api.report(rows);
  assert.equal(result.gross, 2468n);
  assert.equal(result.discount, 200n);
  assert.equal(result.returned, 1134n);
  assert.equal(result.net, 1134n);
  assert.equal(result.sales, 2);
  assert.equal(result.returns, 1);
  assert.equal(result.channels.get('微信支付'), 1134n);
  assert.equal(result.days.get('2026-06-02'), 2268n);
  assert.equal(result.products[0].units, 1n);
  assert.equal(api.report(rows, { from: '2026-06-02', to: '2026-06-02' }).net, 2268n);
  assert.equal(api.report(rows, { store: '月光服饰' }).net, 0n);
  assert.equal(api.report(rows, { cashier: '乙' }).net, 1134n);
  assert.throws(() => api.report(rows, { from: '2026-06-03', to: '2026-06-01' }));
  assert.equal(api.reportCsv(result).trimEnd().split('\r\n').length, 4);
  assert.match(api.reportCsv(result), /二店/);
});

test('full backup migrates members, sales and their exact stock without reapplying movements', () => {
  const { db, sale } = shop();
  checkout(db, sale, api.saveMember(db, person).id);
  const raw = exportBackup(db);
  const dest = memory();
  previewRestore(dest, raw).apply();
  assert.deepEqual(api.members(dest), api.members(db));
  assert.deepEqual(api.transactions(dest), api.transactions(db));
  assert.deepEqual(stocks(dest), [2, 4]);
  assert.equal(previewRestore(dest, raw).changed, false);
  assert.throws(() => checkout(dest, sale), /已成交/);
  const file = JSON.parse(raw);
  assert.equal(file.version, 2);
  file.transactions.push(file.transactions[0]);
  assert.throws(() => previewRestore(dest, JSON.stringify(file), 'replace'));
  assert.throws(() => previewRestore(shop().db, raw), /替换/);
  assert.ok(!exportBackup(db, 'orders').includes(person.phone));
});

test('member edits invalidate a pending checkout, and other tabs cannot confirm the same sale', () => {
  const { db, sale } = shop();
  const member = api.saveMember(db, person);
  const pending = api.previewCheckout(db, sale);
  api.deleteMember(db, member);
  assert.throws(() => pending.apply(member.id), /变化/);
  const second = api.previewCheckout(db, sale);
  checkout(db, sale);
  assert.throws(() => second.apply(), /变化/);
  assert.deepEqual(stocks(db), [2, 4]);
  assert.equal(api.transactions(db).length, 1);
});

test('confirmed sales outlive history eviction and retain their original amounts', () => {
  const { db, sale } = shop();
  sale.order.items[0].sku = 'manual';
  for (let i = 1; i <= 101; i++) {
    sale.order.order_no = 'S' + i;
    checkout(db, sale);
  }
  sale.order.order_no = 'S1';
  assert.equal(listOrders(db).length, 100);
  assert.equal(api.report(api.transactions(db)).net, 114534n);
  assert.throws(() => checkout(db, sale), /已成交/);
});

test('a backup with impossible inventory movements cannot replace valid records', () => {
  const { db, sale } = shop();
  checkout(db, sale);
  const file = JSON.parse(exportBackup(db));
  file.transactions[0].changes[0].after = 7;
  const before = db.dump();
  assert.throws(() => previewRestore(db, JSON.stringify(file), 'replace'), /库存/);
  assert.deepEqual(db.dump(), before);
});

test('mutating preview fields cannot change the confirmed member or recorded inventory movement', () => {
  const { db, sale } = shop();
  const m = api.saveMember(db, person);
  const plan = api.previewCheckout(db, sale);
  plan.changes[0].after = 17;
  plan.customers.length = 0;
  plan.apply(m.id);
  assert.equal(api.transactions(db)[0].changes[0].after, 4);
  assert.equal(api.transactions(db)[0].memberId, m.id);
});

test('restore rejects a second return beyond the original sale before writing anything', () => {
  const { db, sale, refund } = shop();
  checkout(db, sale);
  checkout(db, refund);
  refund.order.order_no = 'RT2';
  assert.throws(() => checkout(db, refund), /可退/);
  const file = JSON.parse(exportBackup(db));
  const second = structuredClone(file.transactions[0]);
  second.id = 'extra-return';
  second.order.order_no = 'RT2';
  second.order.returned_items[0].sku = ' ts-m ';
  second.changes = [{ sku: 'Ts-M', before: 5, after: 6 }];
  file.transactions.unshift(second);
  file.products.find(p => p.sku === 'Ts-M').stock = 6;
  const before = db.dump();
  for (const mode of ['replace', 'merge']) {
    assert.throws(() => previewRestore(mode === 'replace' ? db : memory(), JSON.stringify(file), mode), /可退/);
  }
  assert.deepEqual(db.dump(), before);
});

test('restore refuses a refund reassigned to a different existing member', () => {
  const { db, sale, refund } = shop();
  const first = api.saveMember(db, person);
  const other = api.saveMember(db, { code: '002', name: '乙', phone: '' });
  checkout(db, sale, first.id);
  checkout(db, refund);
  const file = JSON.parse(exportBackup(db));
  file.transactions[0].memberId = other.id;
  const dest = memory();
  assert.throws(() => previewRestore(dest, JSON.stringify(file), 'replace'), /会员/);
  assert.deepEqual(dest.dump(), {});
});

test('restore preserves unlinked returns, same-number sales in different stores and deleted members', () => {
  const { db, sale, refund } = shop();
  const m = api.saveMember(db, person);
  checkout(db, sale, m.id);
  checkout(db, refund, '', day - 1000);
  api.deleteMember(db, m);
  sale.order.store_name = '二店';
  checkout(db, sale);
  refund.order.original_order_no = 'external';
  refund.order.order_no = 'external-refund';
  checkout(db, refund);
  const dest = memory();
  previewRestore(dest, exportBackup(db)).apply();
  assert.deepEqual(api.transactions(dest), api.transactions(db));
});

test('a legacy catalog using a reserved SKU can be backed up and renamed without a false stock movement', () => {
  const { db, sale } = shop();
  const items = listProducts(db);
  const old = items.find(p => p.sku === form.sku);
  old.sku = '~MANUAL-0123456789ABCDEF';
  db.setItem(productKey, JSON.stringify(items));
  sale.order.items[0].sku = old.sku.toLowerCase();
  const dest = memory();
  previewRestore(dest, exportBackup(db)).apply();
  assert.deepEqual(listProducts(dest), items);
  assert.throws(() => checkout(dest, sale), /手工/);
  assert.deepEqual(stocks(dest), [2, 5]);
  saveProduct(dest, form, old);
  assert.deepEqual(checkout(dest, sale).changes, []);
  assert.deepEqual(stocks(dest), [5, 2]);
});

test('posting a sale after a same-number external return cannot create an unrestorable ledger', () => {
  const { db, sale, refund } = shop();
  const m = api.saveMember(db, person);
  checkout(db, refund, m.id);
  const before = db.dump();
  assert.throws(() => checkout(db, sale), /会员/);
  assert.deepEqual(db.dump(), before);
  checkout(db, sale, m.id);
  const dest = memory();
  previewRestore(dest, exportBackup(db)).apply();
  assert.deepEqual(api.transactions(dest), api.transactions(db));
});

test('linked return cannot refund list price after discount, including backup and late sale', () => {
  const { db, sale, refund } = shop();
  sale.order.items[0].unit_price_cents = 1000;
  sale.order.discount_cents = 200;
  refund.order.returned_items[0].unit_price_cents = 1000;
  checkout(db, sale);
  const before = db.dump();
  assert.throws(() => checkout(db, refund), /可退金额/);
  assert.deepEqual(db.dump(), before);
  const external = memory();
  checkout(external, refund);
  assert.throws(() => checkout(external, sale), /可退金额/);
  refund.order.returned_items[0].unit_price_cents = 800;
  checkout(db, refund);
  assert.equal(api.report(api.transactions(db)).net, 0n);
  const file = JSON.parse(exportBackup(db));
  file.transactions[0].order.returned_items[0].unit_price_cents = 801;
  for (const mode of ['merge', 'replace']) {
    const dest = memory();
    assert.throws(() => previewRestore(dest, JSON.stringify(file), mode), /可退金额/);
    assert.deepEqual(dest.dump(), {});
  }
});

test('pricing a partial return splits the last cent and counts only prior returns for this sale', () => {
  const { db, sale, refund } = shop();
  Object.assign(sale.order.items[0], { qty: 3, unit_price_cents: 1000 });
  checkout(db, sale);
  const quote = () => api.priceReturn(db, refund.order);
  const line = refund.order.returned_items[0];
  line.qty = 3;
  assert.deepEqual(quote(), [
    { ...line, qty: 1, unit_price_cents: 966 },
    { ...line, qty: 2, unit_price_cents: 967 },
  ]);
  line.qty = 1;
  assert.deepEqual(quote(), [{ ...line, unit_price_cents: 966 }]);
  refund.order.returned_items = quote();
  checkout(db, refund);
  refund.order.order_no = 'R2';
  refund.order.returned_items[0].qty = 2;
  refund.order.returned_items = quote();
  assert.equal(refund.order.returned_items.reduce((n, i) => n + i.qty * i.unit_price_cents, 0), 1934);
  checkout(db, refund);
  assert.equal(api.report(api.transactions(db)).net, 0n);
  assert.throws(quote, /可退数量/);
  const dest = memory();
  previewRestore(dest, exportBackup(db)).apply();
  assert.equal(api.report(api.transactions(dest)).net, 0n);
});

test('refund ceiling is checked per SKU, even when the order total still balances', () => {
  const { db, sale, refund } = shop();
  addProduct(sale.order.items, listProducts(db)[0]);
  checkout(db, sale);
  refund.order.returned_items = structuredClone(sale.order.items);
  const quote = api.priceReturn(db, refund.order);
  assert.deepEqual(quote.map(i => i.unit_price_cents), [1184, 1184]);
  quote[0].unit_price_cents++;
  quote[1].unit_price_cents--;
  refund.order.returned_items = quote;
  const before = db.dump();
  assert.throws(() => checkout(db, refund), /可退金额/);
  assert.deepEqual(db.dump(), before);
});

test('browser trim variants cannot convert linked refunds to unchecked external returns', () => {
  for (const field of ['original_order_no', 'store_name']) {
    const { db, sale, refund } = shop();
    checkout(db, sale);
    refund.order[field] = '\u3000' + refund.order[field] + '\uFEFF';
    refund.order.returned_items[0].unit_price_cents = 1234;
    const before = db.dump();
    assert.throws(() => checkout(db, refund), /可退金额/);
    assert.deepEqual(db.dump(), before);
    refund.order.returned_items = api.priceReturn(db, refund.order);
    checkout(db, refund);
    refund.order.order_no = 'R2';
    const posted = db.dump();
    assert.throws(() => checkout(db, refund), /可退数量/);
    assert.deepEqual(db.dump(), posted);
    assert.deepEqual(stocks(db), [2, 5]);
    const file = JSON.parse(exportBackup(db));
    assert.equal(file.transactions[0].order[field], refund.order[field]);
    file.transactions[0].order.returned_items[0].unit_price_cents = 1234;
    const raw = JSON.stringify(file);
    const audit = reviewBackupRefunds(raw);
    assert.equal(audit.unmatched.length, 0);
    assert.equal(audit.excess[0].excess_cents, '100');
    for (const mode of ['merge', 'replace']) {
      const dest = memory();
      assert.throws(() => previewRestore(dest, raw, mode), /可退金额/);
      assert.deepEqual(dest.dump(), {});
    }
  }
});

test('stock, return pricing and both reports use the same trimmed SKU and shop', () => {
  const { db, sale, refund } = shop();
  sale.order.items[0].sku = '\u00a0Ts-M\u3000';
  checkout(db, sale);
  assert.deepEqual(stocks(db), [2, 4]);
  refund.order.store_name += '\u3000';
  refund.order.cashier = '\uFEFF' + sale.order.cashier;
  refund.order.returned_items = api.priceReturn(db, refund.order);
  assert.equal(refund.order.returned_items[0].unit_price_cents, 1134);
  refund.order.returned_items[0].sku = 'TS-M';
  checkout(db, refund);
  const ledger = api.transactions(db);
  const r = api.report(ledger, { store: sale.order.store_name, cashier: sale.order.cashier });
  assert.equal(r.net, 0n);
  assert.deepEqual(r.products.map(p => p.units), [0n]);
  assert.equal(settle(ledger).net, 0n);
  assert.equal(ledger[1].order.items[0].sku, '\u00a0Ts-M\u3000');
});

test('order imports reject required fields that look empty after pasting', () => {
  const { sale, refund } = shop();
  const blank = '\u3000\u00A0\uFEFF';
  for (const data of [
    ...['store_name', 'cashier', 'order_no', 'payment_method'].map(field => ({ ...sale.order, [field]: blank })),
    { ...refund.order, original_order_no: blank },
    ...['sku', 'name', 'spec'].map(field => ({
      ...sale.order, items: [{ ...sale.order.items[0], [field]: blank }],
    })),
  ]) assert.throws(() => parseImport(JSON.stringify(data)));
});

for (const [kind, damage, reason] of [
  ['zero quantity', row => { row.order.items[0].qty = 0; }, /第 1 笔.*S1.*格式异常/],
  ['missing payment', row => { row.order.payment_method = '　'; }, /第 1 笔.*S1.*格式异常/],
  ['inconsistent stock', row => { row.changes[0].after += 10; }, /第 1 笔.*S1.*库存变化与成交明细不符/],
]) {
  test('checkout refuses an unrelated ledger row with ' + kind + ' before writing anything', () => {
    const { db, sale, refund } = shop();
    const member = api.saveMember(db, person);
    checkout(db, sale, member.id);
    const good = exportBackup(db);
    const ledger = api.transactions(db);
    damage(ledger[0]);
    db.setItem(api.transactionKey, JSON.stringify(ledger));
    const before = db.dump();
    const writes = [];
    const watched = { getItem: db.getItem, setItem: k => writes.push(k), removeItem: k => writes.push(k) };
    sale.order.order_no = 'S2';
    refund.order.original_order_no = 'EXTERNAL';
    for (const record of [sale, refund]) {
      assert.throws(() => checkout(watched, record), reason);
      assert.deepEqual(writes, []);
      assert.deepEqual(db.dump(), before);
    }
    previewRestore(db, good, 'replace').apply();
    checkout(db, sale);
    assert.deepEqual(stocks(db), [2, 3]);
    assert.equal(api.transactions(db).length, 2);
  });
}

test('original picker prices only the selected manual SKU, without changing the draft or stock', () => {
  const { db, sale, refund } = shop();
  const shirt = { ...sale.order.items[0], sku: '~manual-0123456789abcdef', qty: 3, unit_price_cents: 1000 };
  sale.order.items = [shirt];
  checkout(db, sale);
  refund.order.returned_items = [];
  const before = db.dump();
  const pick = api.returnChoices(db, refund.order);
  assert.equal(pick.lines[0].remaining, 3n);
  assert.throws(() => pick.quote([]), /数量/);
  for (const qty of [-1, 1.5, 2147483648]) assert.throws(() => pick.quote([qty]), /数量/);
  assert.throws(() => pick.quote([0]), /不能为空/);
  assert.throws(() => pick.quote([4]), /可退数量/);
  const first = pick.quote([1]);
  assert.deepEqual(first.items, [{ ...shirt, qty: 1, unit_price_cents: 966 }]);
  assert.equal(first.total, 966n);
  assert.equal(pick.quote([3]).total, 2900n);
  assert.deepEqual(refund.order.returned_items, []);
  assert.deepEqual(db.dump(), before);
  refund.order.returned_items = first.items;
  checkout(db, refund);
  assert.throws(() => pick.quote([1]), /已变化/);
  refund.order.order_no = 'R2';
  const next = api.returnChoices(db, refund.order);
  const { sold, returned, remaining } = next.lines[0];
  assert.deepEqual([sold, returned, remaining], [3n, 1n, 2n]);
  assert.throws(() => next.quote([3]), /可退数量/);
  const last = next.quote([2]);
  assert.equal(last.total, 1934n);
  refund.order.returned_items = last.items;
  checkout(db, refund);
  const done = api.returnChoices(db, refund.order);
  assert.equal(done.lines[0].remaining, 0n);
  assert.throws(() => done.quote([1]), /可退数量/);
  assert.deepEqual(stocks(db), [2, 5]);
  assert.equal(api.report(api.transactions(db)).net, 0n);
});

test('original picker groups only matching SKU keys, checks the store and refuses unsettled reads', () => {
  const { db, sale, refund } = shop();
  sale.order.discount_cents = 0;
  const first = sale.order.items[0];
  sale.order.items.push({ ...first, sku: 'ts-m', unit_price_cents: 5 },
    { ...first, sku: '~manual-0000000000000001', unit_price_cents: 50 });
  checkout(db, sale);
  const draft = refund.order;
  assert.throws(() => api.returnChoices(db, { ...draft, store_name: '别店' }), /同店/);
  assert.throws(() => api.returnChoices(db, { ...draft, original_order_no: '' }), /请先填写/);
  draft.original_order_no = ' S1 ';
  const pick = api.returnChoices(db, draft);
  assert.deepEqual(pick.lines.map(l => [l.sku, l.sold]), [['Ts-M', 2n], ['~manual-0000000000000001', 1n]]);
  assert.equal(pick.quote([1, 1]).total, 55n);
  assert.equal(pick.quote([0, 1]).items[0].sku, sale.order.items[2].sku);
  draft.original_order_no = 'S2';
  assert.throws(() => pick.quote([1, 0]), /已变化/);
  draft.original_order_no = 'S1';
  db.setItem(pendingKey, '1');
  assert.throws(() => api.returnChoices(db, draft), /写入尚未完成/);
  assert.throws(() => pick.quote([1, 0]), /写入尚未完成/);
});

test('the catalog reserves manual SKUs after the same Unicode folding used at checkout', () => {
  const { db, sale } = shop();
  const original = listProducts(db).find(item => item.sku === form.sku);
  const alias = '~MANUAL-0123456789ABCDE\u212A'; // Kelvin sign folds to ASCII k.
  const before = db.dump();
  for (const old of [null, original]) {
    assert.throws(() => saveProduct(db, { ...form, sku: '　' + alias + ' ' }, old), /保留给手工/);
    assert.deepEqual(db.dump(), before);
  }

  // Preserve the original spelling and case-insensitive matching outside that namespace.
  const good = saveProduct(db, { ...form, sku: 'J\u212A-7' }, original);
  assert.equal(good.sku, 'J\u212A-7');
  sale.order.items[0].sku = 'jk-7';
  assert.deepEqual(checkout(db, sale).changes, [{ sku: good.sku, before: 5, after: 4 }]);
});

test('an old Unicode alias can be restored and renamed without changing historical manual receipts', () => {
  const { db, sale } = shop();
  const products = listProducts(db);
  const old = products.find(item => item.sku === form.sku);
  old.sku = '~MANUAL-0123456789ABCDE\u212A';
  db.setItem(productKey, JSON.stringify(products));
  const dest = memory();
  previewRestore(dest, exportBackup(db)).apply();
  const before = dest.dump();
  sale.order.items[0].sku = old.sku.toLowerCase();
  assert.throws(() => checkout(dest, sale), /改号/);
  assert.deepEqual(dest.dump(), before);
  saveProduct(dest, form, old);
  assert.deepEqual(checkout(dest, sale).changes, []);
  assert.deepEqual(stocks(dest), [5, 2]);
});
