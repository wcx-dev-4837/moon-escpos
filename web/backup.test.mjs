import assert from 'node:assert/strict';
import test from 'node:test';
import { captureInterruption, exportBackup, previewRestore, reviewBackupRefunds } from '../_build/site/backup.mjs';
import { pendingKey } from '../_build/site/storage.mjs';
import { localTime, settle } from '../_build/site/reconcile.mjs';
import { memberKey, previewCheckout, report, transactionKey, transactions } from '../_build/site/store.mjs';
import { productKey, seedDemoProducts, listProducts, saveProduct, deleteProduct } from '../_build/site/catalog.mjs';
import { deleteOrder, listOrders, orderKey, saveOrder } from '../_build/site/history.mjs';
import examples from '../_build/site/examples.mjs';

function memory(initial = {}) {
  const data = new Map(Object.entries(initial));
  return { getItem: k => data.get(k) ?? null, setItem: (k, v) => data.set(k, v),
    removeItem: k => data.delete(k), dump: () => Object.fromEntries(data) };
}

function sample() {
  const source = memory();
  seedDemoProducts(source);
  for (const [template, order] of Object.entries(examples)) {
    saveOrder(source, { template, order, paper: '80mm', withLogo: true, beep: false });
  }
  return source;
}

const product = { sku: 'jk-XL-nvy', name: '本店款式', color: '青色', size: 'L',
  price: '18.09', barcode: '00000017', stock: '0' };

test('full backup round trips six products and all three templates without touching other site data', () => {
  const source = sample();
  const raw = exportBackup(source);
  const dest = memory({ other: 'keep' });
  const plan = previewRestore(dest, raw);
  assert.deepEqual(dest.dump(), { other: 'keep' });
  assert.equal(plan.products.after, 6);
  assert.equal(plan.orders.after, 3);
  plan.apply();
  assert.deepEqual(listProducts(dest), listProducts(source));
  assert.deepEqual(listOrders(dest), listOrders(source));
  assert.equal(dest.getItem('other'), 'keep');
  assert.equal(previewRestore(dest, raw).changed, false);
});

function restoredCatalog() {
  const source = memory();
  saveProduct(source, product);
  const file = JSON.parse(exportBackup(source, 'products'));
  // Reordering JSON fields must not make a search hit look like a stale record.
  file.products[0] = Object.fromEntries(Object.entries(file.products[0]).reverse());
  const dest = memory();
  previewRestore(dest, JSON.stringify(file), 'replace').apply();
  return dest;
}

test('a restored search hit can be edited once but stale stock still blocks writes', () => {
  const storage = restoredCatalog();
  const [hit] = listProducts(storage, product.sku);
  saveProduct(storage, { ...product, stock: '3' }, hit);
  assert.throws(() => saveProduct(storage, product, hit), /已被修改/);
  assert.throws(() => deleteProduct(storage, hit), /已被修改/);
  assert.equal(listProducts(storage)[0].stock, 3);
});

test('a restored search hit can be deleted regardless of JSON field order', () => {
  const storage = restoredCatalog();
  const [hit] = listProducts(storage, product.barcode);
  deleteProduct(storage, hit);
  assert.deepEqual(listProducts(storage), []);
});

test('merge keeps local SKU and barcode conflicts and deduplicates receipts independently of id', () => {
  const source = sample();
  const dest = memory();
  saveProduct(dest, product);
  saveProduct(dest, { ...product, sku: 'local', barcode: '6901234500028' });
  saveOrder(dest, { template: 'sale', order: examples.sale, paper: '80mm', withLogo: true });
  const plan = previewRestore(dest, exportBackup(source));
  assert.equal(plan.products.skipped, 2);
  assert.equal(plan.orders.skipped, 1);
  plan.apply();
  assert.equal(listProducts(dest, '00000017')[0].unit_price_cents, 1809);
  assert.equal(listProducts(dest).length, 6);
  assert.equal(listOrders(dest).length, 3);
});

test('replace changes only the included collection, including intentional empty lists', () => {
  const dest = sample();
  const orders = listOrders(dest);
  const file = exportBackup(memory(), 'products');
  assert.ok(!('orders' in JSON.parse(file)));
  previewRestore(dest, file, 'replace').apply();
  assert.deepEqual(listProducts(dest), []);
  assert.deepEqual(listOrders(dest), orders);
  saveProduct(dest, product);
  previewRestore(dest, exportBackup(memory(), 'orders'), 'replace').apply();
  assert.deepEqual(listOrders(dest), []);
  assert.equal(listProducts(dest).length, 1);
});

test('invalid files, ambiguous keys and impossible receipts fail before any changes', () => {
  const dest = sample();
  const before = dest.dump();
  const backup = JSON.parse(exportBackup(dest));
  const row = backup.orders.find(r => r.template === 'sale');
  const invalid = [
    { ...backup, version: 9 }, { ...backup, format: 'other' }, { ...backup, products: null },
    { ...backup, products: [backup.products[0], backup.products[0]] },
    { ...backup, orders: [row, row] }, { ...backup, orders: [{ ...row, paper: 'wrong' }] },
    { ...backup, orders: [{ ...row, order: { ...row.order, discount_cents: 999999 } }] },
    { ...backup, orders: [{ ...row, printHex: 'raw' }] }, examples.sale,
  ];
  for (const raw of [...invalid.map(o => JSON.stringify(o)), '{',
    JSON.stringify(backup).replace('"qty":', '"qty":999,"qty":')]) {
    assert.throws(() => previewRestore(dest, raw, 'replace'));
  }
  assert.deepEqual(dest.dump(), before);
});

test('history deletion checks the selected snapshot even when a restore reused its ID', () => {
  const db = sample();
  const [selected] = listOrders(db);
  const restored = JSON.parse(exportBackup(db, 'orders'));
  restored.orders[0].order.cashier = '另一位收银员';
  previewRestore(db, JSON.stringify(restored), 'replace').apply();
  const before = db.dump();
  assert.throws(() => deleteOrder(db, selected.id, selected), /已变化/);
  assert.deepEqual(db.dump(), before);
  const [fresh] = listOrders(db);
  deleteOrder(db, fresh.id, fresh);
  assert.equal(listOrders(db).length, 2);
  assert.throws(() => deleteOrder(db, fresh.id, fresh), /已变化/);
  db.setItem(orderKey, JSON.stringify([fresh, selected]));
  const duplicate = db.dump();
  assert.throws(() => deleteOrder(db, fresh.id, fresh), /重复|已变化/);
  assert.deepEqual(db.dump(), duplicate);
});

test('a full order history never evicts existing local orders on merge', () => {
  const dest = memory();
  for (let i = 0; i < 100; i++) {
    saveOrder(dest, { template: 'sale', paper: '58mm', order: { ...examples.sale, order_no: String(i) } });
  }
  const before = listOrders(dest);
  const plan = previewRestore(dest, exportBackup(sample(), 'orders'));
  assert.equal(plan.orders.full, 3);
  assert.equal(plan.changed, false);
  assert.deepEqual(listOrders(dest), before);
});

test('changes after preview invalidate restore before any write', () => {
  const dest = memory();
  const plan = previewRestore(dest, exportBackup(sample()), 'replace');
  saveProduct(dest, product);
  const before = dest.dump();
  assert.throws(() => plan.apply(), /变化/);
  assert.deepEqual(dest.dump(), before);
});

test('second write quota failure rolls back existing or absent first key', () => {
  for (const existing of [false, true]) {
    const dest = memory();
    if (existing) saveProduct(dest, product);
    const before = dest.dump();
    const plan = previewRestore(dest, exportBackup(sample()), 'replace');
    let writes = 0;
    const write = dest.setItem;
    dest.setItem = (key, value) => {
      if (key !== pendingKey && ++writes === 2) throw new DOMException('full', 'QuotaExceededError');
      write(key, value);
    };
    assert.throws(() => plan.apply(), /写入/);
    assert.deepEqual(dest.dump(), before);
  }
});

test('damaged local records require explicit replacement but do not block an unrelated export', () => {
  const dest = sample();
  const raw = exportBackup(dest, 'products');
  dest.setItem('moon-escpos.products.v1', '{');
  assert.throws(() => exportBackup(dest), /商品库数据异常/);
  assert.equal(JSON.parse(exportBackup(dest, 'orders')).orders.length, 3);
  assert.throws(() => previewRestore(dest, raw), /替换/);
  const plan = previewRestore(dest, raw, 'replace');
  assert.equal(plan.products.before, null);
  plan.apply();
  assert.equal(listProducts(dest).length, 6);
  assert.equal(listOrders(dest).length, 3);
  dest.setItem('moon-escpos.orders.v1', '{');
  assert.throws(() => exportBackup(dest), /历史订单格式异常/);
});

test('restoring to an empty browser preserves the saved order even if its clock changed', () => {
  const source = sample();
  const records = listOrders(source);
  records[0].savedAt = 0;
  source.setItem('moon-escpos.orders.v1', JSON.stringify(records));
  const dest = memory();
  previewRestore(dest, exportBackup(source, 'orders')).apply();
  assert.deepEqual(listOrders(dest).map(row => row.id), records.map(row => row.id));
});

test('a checkout during export cannot mix old inventory with new transactions', () => {
  const source = memory();
  seedDemoProducts(source);
  const line = { ...examples.sale.items[0], sku: 'TS-M-WHT', qty: 1 };
  const pending = previewCheckout(source, { template: 'sale', paper: '58mm',
    order: { ...examples.sale, items: [line], discount_cents: 0 } });
  let posted = false;
  const concurrent = {
    getItem(key) {
      const value = source.getItem(key);
      if (key === productKey && !posted) {
        posted = true;
        pending.apply();
      }
      return value;
    },
  };
  const dest = memory();
  previewRestore(dest, exportBackup(concurrent)).apply();
  assert.equal(posted, true);
  assert.equal(transactions(dest).length, 1);
  assert.equal(listProducts(dest, 'TS-M-WHT')[0].stock, 44);
  assert.equal(listOrders(dest).length, 1);
});

test('continuous storage changes abort export instead of publishing a mixed snapshot', () => {
  let revision = 0;
  const moving = {
    getItem(key) {
      if (key !== productKey) return null;
      return ++revision % 2 ? '[]' : null;
    },
  };
  assert.throws(() => exportBackup(moving), /变化/);
});

test('a stable but partially propagated checkout cannot be exported between writes', () => {
  const source = memory();
  seedDemoProducts(source);
  const line = { ...examples.sale.items[0], sku: 'TS-M-WHT', qty: 1 };
  const pending = previewCheckout(source, { template: 'sale', paper: '58mm',
    order: { ...examples.sale, items: [line], discount_cents: 0 } });
  const set = source.setItem;
  let partial;
  source.setItem = (key, value) => {
    set(key, value);
    if (key === productKey) partial = memory(source.dump());
  };
  pending.apply();
  assert.equal(listProducts(partial, 'TS-M-WHT')[0].stock, 44);
  assert.equal(transactions(partial).length, 0);
  assert.throws(() => exportBackup(partial), /写入/);
  assert.equal(JSON.parse(exportBackup(source)).transactions.length, 1);
});

test('a failed rollback blocks mixed exports until the remaining collection is restored', () => {
  const source = sample();
  const backup = exportBackup(source);
  const dest = memory();
  // Both empty collections are already present. Only orders and products differ.
  dest.setItem('moon-escpos.members.v1', '[]');
  dest.setItem('moon-escpos.transactions.v1', '[]');
  const write = dest.setItem;
  const remove = dest.removeItem;
  let writes = 0;
  dest.setItem = (key, value) => {
    if (key !== pendingKey && ++writes === 2) throw Error('quota');
    write(key, value);
  };
  dest.removeItem = () => { throw Error('rollback failed'); };
  assert.throws(() => previewRestore(dest, backup, 'replace').apply(), /回滚/);
  assert.throws(() => exportBackup(dest), /写入/);
  dest.setItem = write;
  dest.removeItem = remove;
  previewRestore(dest, backup, 'replace').apply();
  assert.deepEqual(JSON.parse(exportBackup(dest)).orders, listOrders(source));
  assert.deepEqual(listProducts(dest), listProducts(source));
});

test('backup import rejects a fractional cent even when JS rounds it to zero', () => {
  const raw = exportBackup(sample()).replace(/"unit_price_cents":\d+/, '"unit_price_cents":1e-500');
  const dest = memory();
  assert.throws(() => previewRestore(dest, raw));
  assert.deepEqual(dest.dump(), {});
});

test('ambiguous local JSON cannot be silently normalized or survive a confirmed replacement', () => {
  const source = sample();
  source.setItem(memberKey, '[{"id":"m","name":"甲","code":"M","phone":""}]');
  const sale = { template: 'sale', paper: '58mm', order: examples.sale };
  previewCheckout(source, sale).apply();
  const clean = exportBackup(source);
  for (const [key, type, field, extra] of [
    [productKey, 'products', 'stock', '71'],
    [productKey, 'products', 'stock', '18.000000000000000000001'],
    [orderKey, 'orders', 'savedAt', '0'],
    [memberKey, 'members', 'name', '"乙"'],
    [transactionKey, 'transactions', 'savedAt', '0'],
  ]) {
    const db = memory(source.dump());
    const raw = db.getItem(key);
    const ambiguous = extra.includes('.') ? raw.replace(/"stock":\d+/, '"stock":' + extra)
      : raw.replace('"' + field + '":', '"' + field + '":' + extra + ',"' + field + '":');
    assert.notEqual(ambiguous, raw);
    db.setItem(key, ambiguous);
    const before = db.dump();
    assert.throws(() => exportBackup(db), /异常|损坏/, type);
    assert.throws(() => previewRestore(db, clean), /无法合并/);
    assert.throws(() => previewCheckout(db, { ...sale, order: { ...sale.order, order_no: 'S2' } }).apply());
    assert.deepEqual(db.dump(), before);
    db.setItem(pendingKey, '1');
    const plan = previewRestore(db, clean, 'replace');
    assert.equal(plan[type].before, null);
    plan.apply();
    assert.equal(db.getItem(pendingKey), null);
    assert.deepEqual(db.dump(), source.dump());
  }
});

test('a failed checkout and rollback cannot deduct the same item twice on retry', () => {
  const db = memory();
  seedDemoProducts(db);
  const backup = exportBackup(db);
  const item = { ...examples.sale.items[0], sku: 'TS-M-WHT', qty: 1 };
  const sale = { template: 'sale', paper: '58mm',
    order: { ...examples.sale, items: [item], discount_cents: 0 } };
  const write = db.setItem;
  let failed = false;
  db.setItem = (k, v) => {
    if (k === transactionKey) failed = true;
    if (failed && (k === transactionKey || k === productKey)) throw Error('storage unavailable');
    write(k, v);
  };
  assert.throws(() => previewCheckout(db, sale).apply(), /回滚/);
  db.setItem = write;
  assert.equal(listProducts(db, item.sku)[0].stock, 44);
  assert.equal(transactions(db).length, 0);
  const before = db.dump();
  assert.throws(() => previewCheckout(db, sale), /写入/);
  assert.throws(() => previewRestore(db, backup, 'merge'), /写入/);
  assert.throws(() => previewRestore(db, exportBackup(sample(), 'products'), 'replace'), /写入/);
  assert.deepEqual(db.dump(), before);
  previewRestore(db, backup, 'replace').apply();
  previewCheckout(db, sale).apply();
  assert.equal(listProducts(db, item.sku)[0].stock, 44);
  assert.equal(JSON.parse(exportBackup(db)).transactions.length, 1);
});

test('a marker arriving after preview invalidates both checkout and full replacement', () => {
  const db = memory();
  const checkout = previewCheckout(db, { template: 'sale', paper: '58mm', order: examples.sale });
  const restore = previewRestore(db, exportBackup(sample()), 'replace');
  db.setItem(pendingKey, '1');
  const before = db.dump();
  for (const plan of [checkout, restore]) {
    assert.throws(() => plan.apply(), /写入|变化/);
    assert.deepEqual(db.dump(), before);
  }
});

test('interruption evidence preserves only the marker and four exact strings, even if damaged', () => {
  const raw = '  [{"stock":5,"stock":4}]\n';
  const db = memory({ [pendingKey]: '1', [productKey]: raw, [memberKey]: ' [] ',
    [transactionKey]: '{', unrelated: 'do not export' });
  const before = db.dump();
  const file = captureInterruption({ getItem: db.getItem });
  assert.equal(file.format, 'moon-escpos.interruption');
  assert.equal(file.version, 1);
  assert.equal(file.marker, '1');
  assert.equal(file.referenceAt, null);
  const { products, members, orders, transactions } = file.collections;
  assert.deepEqual(products, { state: 'invalid', raw, count: null, differences: null });
  assert.deepEqual(members, { state: 'valid', raw: ' [] ', count: 0, differences: null });
  assert.deepEqual(orders, { state: 'missing', raw: null, count: null, differences: null });
  assert.equal(transactions.raw, '{');
  assert.equal(transactions.state, 'invalid');
  const copy = JSON.stringify(file);
  assert.ok(!copy.includes('do not export'));
  for (const mode of ['replace', 'merge']) {
    assert.throws(() => previewRestore(db, copy, mode), /现场.*不能用于恢复/);
  }
  assert.throws(() => reviewBackupRefunds(copy), /现场/);
  assert.throws(() => exportBackup(db), /写入/);
  assert.deepEqual(db.dump(), before);
});

test('read-only comparison identifies stock and record differences without guessing a missing list', () => {
  const db = sample();
  const trusted = exportBackup(db);
  const rows = listProducts(db);
  const removed = rows.pop();
  rows[0].stock--;
  rows.push({ ...removed, sku: 'LOCAL' });
  db.setItem(productKey, JSON.stringify(rows.reverse()));
  db.setItem(transactionKey, '[]');
  db.setItem(pendingKey, '1');
  const before = db.dump();
  const file = captureInterruption(db, trusted);
  assert.equal(file.referenceAt, JSON.parse(trusted).exportedAt);
  const { products, orders, members, transactions } = file.collections;
  assert.deepEqual(products.differences, [
    { key: 'LOCAL', kind: 'localOnly' },
    { key: 'JK-XL-NVY', kind: 'changed', localStock: 17, referenceStock: 18 },
    { key: removed.sku, kind: 'referenceOnly' },
  ]);
  assert.deepEqual(orders.differences, []);
  assert.deepEqual(transactions.differences, []);
  assert.equal(members.differences, null);
  for (const invalid of [exportBackup(sample(), 'orders'), '{', trusted.replace('"stock":18', '"stock":-1')]) {
    assert.throws(() => captureInterruption(db, invalid));
  }
  assert.deepEqual(db.dump(), before);
});

test('interruption evidence refuses settled, changing or unreadable snapshots without writes', () => {
  assert.throws(() => captureInterruption(memory()), /未完成/);
  for (const target of [productKey, orderKey, memberKey, transactionKey, pendingKey]) {
    let read = false;
    const moving = { getItem(key) {
      if (key === target) {
        if (read) return null;
        read = true;
      }
      return key === pendingKey ? '1' : '[]';
    } };
    assert.throws(() => captureInterruption(moving), /变化/);
  }
  assert.throws(() => captureInterruption({ getItem() { throw Error('denied'); } }), /denied/);
});

test('a failed marker cleanup distinguishes completed writes from a completed rollback', () => {
  for (const rollback of [false, true]) {
    const db = memory();
    seedDemoProducts(db);
    const sale = { template: 'sale', paper: '58mm', order: examples.sale };
    const write = db.setItem, remove = db.removeItem;
    db.removeItem = key => {
      if (key === pendingKey) throw new DOMException('denied', 'SecurityError');
      remove(key);
    };
    db.setItem = (key, value) => {
      if (rollback && key === transactionKey) throw Error('quota');
      write(key, value);
    };
    assert.throws(() => previewCheckout(db, sale).apply(),
      rollback ? /已回滚.*标记/ : /已写入.*标记.*勿重复/);
    assert.equal(db.getItem(pendingKey), '1');
    assert.equal(transactions(db).length, rollback ? 0 : 1);
    assert.equal(listOrders(db).length, rollback ? 0 : 1);
    const before = db.dump();
    assert.throws(() => previewCheckout(db, sale), /写入/);
    assert.deepEqual(db.dump(), before);
  }
});

test('failed recovery preserves the warning until a verified full replacement succeeds', () => {
  const db = memory({ [pendingKey]: '1' });
  const backup = exportBackup(sample());
  const write = db.setItem;
  db.setItem = (k, v) => {
    if (k === productKey) throw Error('quota');
    write(k, v);
  };
  assert.throws(() => previewRestore(db, backup, 'replace').apply(), /写入/);
  assert.deepEqual(db.dump(), { [pendingKey]: '1' });
  db.setItem = write;
  // Even when no collection differs, a confirmed repair must be possible.
  const plan = previewRestore(db, exportBackup(memory()), 'replace');
  assert.ok(plan.changed);
  plan.apply();
  assert.equal(db.getItem(pendingKey), null);
  assert.deepEqual(JSON.parse(exportBackup(db)).transactions, []);
});

test('restore rejects unreportable local years in v1, v2 and backup metadata without writing', () => {
  const source = memory();
  previewCheckout(source, { template: 'sale', paper: '58mm', order: examples.sale }).apply();
  const full = exportBackup(source);
  const old = exportBackup(source, 'orders');
  const firstBad = new Date(10000, 0, 1).getTime();
  for (const [raw, field, why] of [
    [old, 'orders', /第 1 条历史订单.*时间/],
    [full, 'orders', /第 1 条历史订单.*时间/],
    [full, 'transactions', /第 1 笔成交流水.*时间/],
    [old, 'exportedAt', /备份.*时间/],
    [full, 'exportedAt', /备份.*时间/],
  ]) {
    for (const stamp of [firstBad, 8640000000000000, -1]) {
      const file = JSON.parse(raw);
      if (field === 'exportedAt') file.exportedAt = stamp;
      else file[field][0].savedAt = stamp;
      const invalid = JSON.stringify(file);
      const dest = memory({ other: 'keep' });
      const calls = [];
      const watched = { getItem: dest.getItem, setItem: k => calls.push(k), removeItem: k => calls.push(k) };
      for (const mode of ['merge', 'replace']) assert.throws(() => previewRestore(watched, invalid, mode), why);
      if (field === 'transactions') {
        assert.throws(() => reviewBackupRefunds(invalid), why);
        dest.setItem(pendingKey, '1');
        assert.throws(() => previewRestore(watched, invalid, 'replace'), why);
        assert.equal(dest.getItem(pendingKey), '1');
      }
      assert.deepEqual(calls, []);
    }
  }
});

test('the last local millisecond of year 9999 round-trips, the next cannot enter sales or history', () => {
  const firstBad = new Date(10000, 0, 1).getTime();
  const sale = { template: 'sale', paper: '58mm', order: examples.sale };
  const source = memory();
  previewCheckout(source, sale).apply('', firstBad - 1);
  const data = JSON.parse(exportBackup(source));
  data.orders[0].savedAt = data.exportedAt = firstBad - 1;
  const good = JSON.stringify(data);
  const db = memory();
  previewRestore(db, good).apply();
  assert.equal(localTime(listOrders(db)[0].savedAt), '9999-12-31 23:59:59');
  assert.deepEqual([...report(transactions(db)).days.keys()], ['9999-12-31']);
  const later = { ...sale, order: { ...sale.order, order_no: 'LATER' } };
  const before = db.dump();
  assert.throws(() => previewCheckout(db, later).apply('', firstBad), /时间/);
  assert.deepEqual(db.dump(), before);

  // Previously accepted local data must not silently group two days together.
  const corrupt = { ...data.transactions[0], savedAt: firstBad };
  assert.throws(() => report([corrupt]), /时间/);
  assert.throws(() => settle([corrupt]), /时间/);
  db.setItem(transactionKey, JSON.stringify([corrupt]));
  db.setItem(orderKey, JSON.stringify([{ ...data.orders[0], savedAt: firstBad }]));
  const broken = db.dump();
  assert.throws(() => listOrders(db), /历史订单/);
  assert.throws(() => exportBackup(db));
  assert.throws(() => previewCheckout(db, later), /时间/);
  assert.deepEqual(db.dump(), broken);
  previewRestore(db, good, 'replace').apply();
  assert.deepEqual(db.dump(), before);
});
