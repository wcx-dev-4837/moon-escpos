// Exercise the actual built page in a clean Chrome profile with no remote requests.
const { before, after, test } = require('node:test');
const assert = require('node:assert/strict');
const { readFile } = require('node:fs/promises');
const { chromium } = require('playwright-core');

let browser;
before(async () => { browser = await chromium.launch({ channel: 'chrome' }); });
after(async () => { await browser?.close(); });

const url = 'https://receipt.test/';
const button = (page, name) => page.getByRole('button', { name, exact: true });
async function openShop(t) {
  const context = await browser.newContext();
  t.after(() => context.close());
  context.setDefaultTimeout(10000);
  await context.route('**/*', route => {
    const { origin, pathname } = new URL(route.request().url());
    const file = pathname === '/' ? 'index.html' : pathname.slice(1);
    if (origin !== new URL(url).origin || !/^[\w-]+\.(html|css|mjs|svg)$/.test(file)) return route.abort();
    return route.fulfill({ path: '_build/site/' + file });
  });
  const page = await context.newPage();
  await page.goto(url);
  await button(page, '商品库').click();
  await button(page, '新增商品').click();
  const fields = { sku: 'ITEM-1', name: '蓝色外套', color: '蓝', size: 'L', price: '250', stock: '8' };
  for (const [name, value] of Object.entries(fields)) {
    await page.fill('#product-form [name="' + name + '"]', value);
  }
  await button(page, '保存商品').click();
  await page.getByText(fields.name, { exact: true }).waitFor();
  await page.keyboard.press('Escape');
  return page;
}

test('manual items across reloads never decrement ITEM-1 or merge into one product', async t => {
  const page = await openShop(t);
  for (const name of ['黑色衬衫', '红色短裤']) {
    await button(page, '新建销售单').click();
    await button(page, '添加商品').click();
    await page.getByLabel('商品名称', { exact: true }).fill(name);
    await page.getByLabel('单价 (¥)', { exact: true }).fill('20.00');
    await button(page, '确认成交').click();
    await button(page, '确认入账').click();
    await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
    await page.reload();
  }
  const result = await page.evaluate(async () => {
    const { listProducts } = await import('./catalog.mjs');
    const { transactions, report } = await import('./store.mjs');
    const ledger = transactions(localStorage);
    return {
      stock: listProducts(localStorage)[0].stock,
      changes: ledger.flatMap(r => r.changes),
      names: report(ledger).products.map(p => p.name).sort(),
    };
  });
  assert.equal(result.stock, 8);
  assert.deepEqual(result.changes, []);
  assert.deepEqual(result.names, ['红色短裤', '黑色衬衫']);
});

test('history deletion cannot remove a replacement from another tab', async t => {
  const page = await openShop(t);
  await page.click('#save');
  await page.waitForFunction(() => localStorage.getItem('moon-escpos.orders.v1'));
  await page.click('#history-open');
  await page.locator('#records').filter({ hasText: 'POS-20261209-018' }).waitFor();
  const writer = await page.context().newPage();
  await writer.goto(url);
  await writer.evaluate(async () => {
    const { exportBackup, previewRestore } = await import('./backup.mjs');
    const backup = JSON.parse(exportBackup(localStorage, 'orders'));
    backup.orders[0].order.order_no = 'REPLACEMENT';
    previewRestore(localStorage, JSON.stringify(backup), 'replace').apply();
  });
  const before = await writer.evaluate(() => localStorage.getItem('moon-escpos.orders.v1'));
  const alerts = [];
  page.on('dialog', async dialog => {
    if (dialog.type() === 'alert') alerts.push(dialog.message());
    await dialog.accept();
  });
  await button(page, '删除订单').click();
  await page.evaluate(() => navigator.locks.request('moon-escpos.store', () => {}));
  assert.equal(await writer.evaluate(() => localStorage.getItem('moon-escpos.orders.v1')), before);
  assert.match(alerts.join(''), /已变化/);
  await page.locator('#records').filter({ hasText: 'REPLACEMENT' }).waitFor();
});

test('closing and reopening backup cancels an export queued behind another writer', async t => {
  const page = await openShop(t);
  await page.evaluate(() => {
    window.attempts = [];
    HTMLAnchorElement.prototype.click = function () { window.attempts.push(this.download); };
    return new Promise(ready => {
      navigator.locks.request('moon-escpos.store', () => new Promise(resolve => {
        window.releaseWriter = resolve;
        ready();
      }));
    });
  });
  await button(page, '备份与恢复').click();
  await button(page, '下载备份').click();
  assert.ok(await button(page, '下载备份').isDisabled());
  await page.keyboard.press('Escape');
  await button(page, '备份与恢复').click();
  await page.evaluate(async () => {
    window.releaseWriter();
    await navigator.locks.request('moon-escpos.store', () => {});
  });
  assert.deepEqual(await page.evaluate(() => window.attempts), []);
  await button(page, '下载备份').click();
  await page.waitForFunction(() => window.attempts.length === 1);
  assert.match(await page.evaluate(() => window.attempts[0]), /^moon-escpos-all-/);
});

test('another tab cannot download a partial checkout while inventory and ledger are being written',
  t => concurrentDownload(t, true));

test('a reader without Web Locks waits for the remaining storage updates before downloading',
  t => concurrentDownload(t, false));

async function concurrentDownload(t, useLocks) {
  const writer = await openShop(t);
  const reader = await writer.context().newPage();
  await reader.goto(url);
  await button(reader, '备份与恢复').click();
  if (!useLocks) {
    await reader.evaluate(() => { Object.defineProperty(navigator, 'locks', { value: undefined }); });
  }

  // Stage real checkout output, then pause between writes while holding the
  // application's writer lock. This avoids relying on delays or busy waiting.
  await writer.evaluate(async () => {
    const { exclusive } = await import('./storage.mjs');
    const { listProducts, addProduct, productKey } = await import('./catalog.mjs');
    const { previewCheckout } = await import('./store.mjs');
    const { default: examples } = await import('./examples.mjs');
    const items = [];
    addProduct(items, listProducts(localStorage)[0]);
    const writes = [];
    const staged = {
      getItem: key => localStorage.getItem(key),
      setItem: (k, v) => writes.push([k, v]),
      removeItem: k => writes.push([k, null]),
    };
    previewCheckout(staged, { template: 'sale', paper: '58mm',
      order: { ...examples.sale, items, discount_cents: 0 } }).apply();
    window.posting = exclusive(async () => {
      for (const [k, v] of writes) {
        if (v === null) localStorage.removeItem(k);
        else localStorage.setItem(k, v);
        if (k === productKey) await new Promise(resolve => { window.finishPosting = resolve; });
      }
    });
  });
  await writer.waitForFunction(() => !!window.finishPosting);
  await reader.waitForFunction(() => JSON.parse(localStorage.getItem('moon-escpos.products.v1'))[0].stock === 7);
  const download = reader.waitForEvent('download');
  await button(reader, '下载备份').click();
  assert.equal(await button(reader, '下载备份').isDisabled(), true);
  await writer.evaluate(() => { window.finishPosting(); return window.posting; });
  const file = JSON.parse(await readFile(await (await download).path(), 'utf8'));
  assert.equal(file.products[0].stock, 7);
  assert.equal(file.transactions.length, 1);
  assert.equal(file.orders.length, 1);
  assert.equal(file.transactions[0].changes[0].after, file.products[0].stock);
}

test('cashier can reprice a return against the original net amount without changing exchange items', async t => {
  const page = await openShop(t);
  await page.getByLabel('优惠金额 (¥)', { exact: true }).fill('22.80');
  await button(page, '确认成交').click();
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  await page.locator('[data-value="return"]').click();
  const prices = page.getByLabel('单价 (¥)', { exact: true });
  assert.equal(await prices.first().inputValue(), '62.95');
  await button(page, '确认成交').click();
  assert.match(await page.locator('#checkout-error').textContent(), /可退金额/);
  assert.equal(await page.locator('#checkout-apply').isDisabled(), true);
  await page.keyboard.press('Escape');
  await button(page, '按原单实付计算').click();
  assert.equal(await prices.first().inputValue(), '62.10');
  assert.equal(await prices.last().inputValue(), '59.90');
  await button(page, '确认成交').click();
  assert.equal(await page.locator('#checkout-net').textContent(), '¥2.20');
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  assert.equal(await page.evaluate(() => JSON.parse(localStorage.getItem('moon-escpos.transactions.v1'))[0].order.returned_items[0].unit_price_cents), 6210);
});

test('legacy refund audit is read-only, downloadable and rejected as a restore input', async t => {
  const page = await openShop(t);
  const fixture = 'web/fixtures/v031-overrefund.json';
  const rows = JSON.parse(await readFile(fixture, 'utf8')).transactions;
  const snapshot = () => page.evaluate(() => JSON.stringify(localStorage));
  await page.evaluate(data => localStorage.setItem('moon-escpos.transactions.v1', data), JSON.stringify(rows));
  const before = await snapshot();
  await button(page, '备份与恢复').click();
  await button(page, '核对本机流水').click({ timeout: 3000 });
  const summary = page.locator('#backup-audit-result');
  await summary.getByText(/超额.*2.00/).first().waitFor();
  assert.match(await summary.textContent(), /RT-20261210-003/);
  const download = page.waitForEvent('download');
  await button(page, '下载核对副本').click();
  const path = await (await download).path();
  const file = JSON.parse(await readFile(path, 'utf8'));
  assert.deepEqual(JSON.parse(file.rawTransactions), rows);
  assert.equal(file.excess[0].excess_cents, '200');
  const selectFile = async path => {
    const input = page.waitForEvent('filechooser');
    await button(page, '选择备份文件').click();
    await (await input).setFiles(path);
  };
  await selectFile(path);
  await page.locator('#backup-error').filter({ hasText: '不能用于恢复' }).waitFor();
  assert.equal(await page.isVisible('#backup-apply'), false);
  assert.equal(await page.isVisible('#backup-audit-download'), false);
  await selectFile(fixture);
  await button(page, '核对所选文件').click();
  await summary.getByText(/超额.*2.00/).first().waitFor();
  assert.equal(await page.isVisible('#backup-apply'), false);
  assert.equal(await snapshot(), before);
});

test('a read-only review retires a pending restore preview until the user reselects a mode', async t => {
  const page = await openShop(t);
  const file = JSON.parse(await readFile('web/fixtures/v031-overrefund.json','utf8'));
  file.transactions[0].order.returned_items[0].unit_price_cents = 800;
  await button(page, '备份与恢复').click();
  await page.setInputFiles('#backup-file', {
    name: 'valid.json', mimeType: 'application/json', buffer: Buffer.from(JSON.stringify(file)),
  });
  await button(page, '替换').click();
  assert.ok(await page.isVisible('#backup-apply'));
  await button(page, '核对所选文件').click();
  assert.equal(await page.isVisible('#backup-apply'), false);
  assert.ok(await page.isVisible('#backup-audit-download'));
  await button(page, '替换').click();
  assert.equal(await page.isVisible('#backup-audit-download'), false);
  assert.ok(await page.isVisible('#backup-apply'));
});

test('interrupted writes block checkout until a full replacement is explicitly confirmed', async t => {
  const page = await openShop(t);
  const raw = await page.evaluate(async () => {
    const { exportBackup } = await import('./backup.mjs');
    const original = exportBackup(localStorage);
    localStorage.setItem('moon-escpos.pending.v1', '1');
    return original;
  });
  const marker = () => page.evaluate(() => localStorage.getItem('moon-escpos.pending.v1'));
  await button(page, '保存订单').click();
  await page.locator('#notice').filter({ hasText: '写入尚未完成' }).waitFor();
  assert.equal(await page.evaluate(() => localStorage.getItem('moon-escpos.orders.v1')), null);
  await button(page, '确认成交').click();
  assert.ok(await button(page, '确认入账').isDisabled());
  assert.match(await page.locator('#checkout-error').textContent(), /写入/);
  await page.keyboard.press('Escape');
  await button(page, '备份与恢复').click();
  await page.setInputFiles('#backup-file', {
    name: 'before.json', mimeType: 'application/json', buffer: Buffer.from(raw),
  });
  await page.locator('#backup-error').filter({ hasText: '写入' }).waitFor();
  await button(page, '替换').click();
  assert.match(await page.locator('#backup-summary').textContent(), /未完成/);
  page.once('dialog', dialog => dialog.dismiss());
  await button(page, '确认恢复').click();
  assert.equal(await marker(), '1');
  page.once('dialog', dialog => dialog.accept());
  await button(page, '确认恢复').click();
  await page.locator('#backup-dialog').waitFor({ state: 'hidden' });
  assert.equal(await marker(), null);
  await button(page, '确认成交').click();
  assert.ok(await button(page, '确认入账').isEnabled());
});

test('interrupted store can inspect, compare and download evidence without authorizing recovery', async t => {
  const page = await openShop(t);
  await page.setViewportSize({ width: 375, height: 740 });
  await button(page, '备份与恢复').click();
  assert.equal(await page.isVisible('#backup-interruption'), false);
  await page.keyboard.press('Escape');
  const trusted = await page.evaluate(async () => {
    const { exportBackup } = await import('./backup.mjs');
    const raw = exportBackup(localStorage);
    const key = 'moon-escpos.products.v1';
    const products = JSON.parse(localStorage.getItem(key));
    products[0].stock--;
    localStorage.setItem(key, JSON.stringify(products));
    localStorage.setItem('moon-escpos.transactions.v1', '{');
    localStorage.setItem('moon-escpos.pending.v1', '1');
    return raw;
  });
  const snapshot = () => page.evaluate(() => JSON.stringify(localStorage));
  const before = await snapshot();
  await button(page, '备份与恢复').click();
  assert.ok(await page.isVisible('#backup-interruption'));
  assert.equal(await page.isVisible('#backup-count'), false);
  await button(page, '核对中断现场').click();
  const result = page.locator('#backup-incident-result');
  await result.filter({ hasText: '未通过校验' }).waitFor();
  assert.match(await result.textContent(), /会员.*未保存/);
  const downloadFile = async () => {
    const pending = page.waitForEvent('download');
    await button(page, '下载现场副本').click();
    return (await pending).path();
  };
  const path = await downloadFile();
  const copy = JSON.parse(await readFile(path, 'utf8'));
  assert.equal(copy.referenceAt, null);
  assert.equal(copy.collections.transactions.raw, '{');
  assert.equal(copy.collections.products.raw, JSON.parse(before)['moon-escpos.products.v1']);
  await page.setInputFiles('#backup-file', path);
  await page.locator('#backup-error').filter({ hasText: '不能用于恢复' }).waitFor();
  await button(page, '对照所选备份').click();
  await result.filter({ hasText: '不能用于恢复' }).waitFor();
  assert.equal(await page.isVisible('#backup-incident-download'), false);
  await page.setInputFiles('#backup-file', {
    name: 'trusted.json', mimeType: 'application/json', buffer: Buffer.from(trusted),
  });
  await button(page, '替换').click();
  assert.ok(await button(page, '确认恢复').isEnabled());
  await button(page, '对照所选备份').click();
  await result.filter({ hasText: 'ITEM-1' }).waitFor();
  assert.match(await result.textContent(), /备份 8.*本机 7/);
  assert.equal(await page.isVisible('#backup-apply'), false);
  assert.ok(await page.locator('#backup-dialog').evaluate(el => el.scrollWidth <= el.clientWidth));
  const compared = JSON.parse(await readFile(await downloadFile(), 'utf8'));
  assert.equal(compared.referenceAt, JSON.parse(trusted).exportedAt);
  assert.equal(compared.collections.products.differences[0].localStock, 7);
  assert.equal(await snapshot(), before);
  await button(page, '替换').click();
  assert.equal(await page.isVisible('#backup-incident-download'), false);
  assert.equal(await snapshot(), before);
});

test('another tab changing the interruption retires the evidence and pending download', async t => {
  const page = await openShop(t);
  const writer = await page.context().newPage();
  await writer.goto(url);
  await button(page, '备份与恢复').click();
  await writer.evaluate(() => localStorage.setItem('moon-escpos.pending.v1', '1'));
  await button(page, '核对中断现场').click();
  await page.locator('#backup-incident-download').waitFor();
  await writer.evaluate(() => localStorage.setItem('moon-escpos.members.v1', '[]'));
  await page.locator('#backup-incident-download').waitFor({ state: 'hidden' });
  assert.equal(await page.locator('#backup-incident-result').textContent(), '');
  await page.locator('#backup-error').filter({ hasText: '已变化' }).waitFor();
  await writer.evaluate(() => localStorage.removeItem('moon-escpos.pending.v1'));
  await page.locator('#backup-interruption').waitFor({ state: 'hidden' });
  await page.locator('#backup-count').filter({ hasText: '商品 1 款' }).waitFor();
});

test('pasted store and receipt padding never turn a linked refund into an external refund', async t => {
  const page = await openShop(t);
  const post = async () => {
    await button(page, '确认成交').click();
    await button(page, '确认入账').click();
    await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  };
  await post();
  await page.locator('[data-value="return"]').click();
  await page.getByLabel('原订单编号', { exact: true }).fill('\u3000POS-20261209-018');
  await page.getByLabel('门店名称', { exact: true }).fill('月光服饰\u00a0');
  await page.getByLabel('单价 (¥)', { exact: true }).first().fill('69.00');
  await button(page, '确认成交').click();
  assert.ok(await button(page, '确认入账').isDisabled());
  assert.match(await page.locator('#checkout-error').textContent(), /可退金额/);
  await page.keyboard.press('Escape');
  await button(page, '按原单实付计算').click();
  await post();
  await button(page, '销售报表').click();
  assert.equal(await page.locator('#report-store option').count(), 2);
  await page.selectOption('#report-store', '月光服饰');
  assert.equal(await page.locator('#report-net').textContent(), '¥204.95');
});

for (const kind of ['product', 'member']) {
  test(kind + ' saves queued before cancel or close cannot change the next edit', async t => {
    const page = await openShop(t);
    const writer = await page.context().newPage();
    await writer.goto(url);
    await page.bringToFront();
    const open = kind === 'product' ? '#catalog-open' : '#member-open';
    const form = page.locator('#' + kind + '-form');
    const submit = form.locator('.primary');
    const key = 'moon-escpos.' + kind + 's.v1';
    const read = () => page.evaluate(k => localStorage.getItem(k), key);
    const before = await read();
    const data = kind === 'product'
      ? { sku: 'ITEM-2', name: '旧草稿', color: '白', size: 'M', price: '12', stock: '4' }
      : { code: 'M2', name: '旧草稿' };
    const fill = async fields => {
      for (const [name, value] of Object.entries(fields)) await form.locator('[name="' + name + '"]').fill(value);
    };
    async function queueSave() {
      await writer.evaluate(() => new Promise(ready => {
        navigator.locks.request('moon-escpos.store', () => new Promise(release => {
          window.release = release;
          ready();
        }));
      }));
      await submit.dblclick();
      assert.ok(await submit.isDisabled());
      assert.equal(await page.evaluate(async () =>
        (await navigator.locks.query()).pending.filter(lock => lock.name === 'moon-escpos.store').length), 1);
    }
    async function releaseWriter() {
      await writer.evaluate(async () => {
        window.release();
        await navigator.locks.request('moon-escpos.store', () => {});
      });
    }
    await page.click(open);
    for (const cancel of ['cancel', 'close']) {
      await page.click('#' + kind + '-new');
      await fill(data);
      await queueSave();
      if (cancel === 'cancel') await page.click('#' + kind + '-cancel');
      else {
        await page.keyboard.press('Escape');
        await page.click(open);
      }
      await page.click('#' + kind + '-new');
      await fill({ ...data, name: '新草稿' });
      await releaseWriter();
      assert.equal(await read(), before);
      assert.equal(await form.isVisible(), true);
      assert.equal(await form.locator('[name="name"]').inputValue(), '新草稿');
      assert.equal(await submit.isEnabled(), true);
      if (cancel === 'cancel') await page.click('#' + kind + '-cancel');
    }
    await submit.click();
    await form.waitFor({ state: 'hidden' });
    const saved = await read();
    assert.equal(JSON.parse(saved)[0].name, '新草稿');

    const entry = page.locator('article').filter({ hasText: '新草稿' });
    const edit = button(entry, kind === 'product' ? '编辑' : '编辑会员');
    await edit.click();
    await fill({ name: '取消的修改' });
    await queueSave();
    await page.click('#' + kind + '-cancel');
    await edit.click();
    await fill({ name: '最新修改' });
    await releaseWriter();
    assert.equal(await read(), saved);
    assert.equal(await form.locator('[name="name"]').inputValue(), '最新修改');
    await submit.click();
    await form.waitFor({ state: 'hidden' });
    const updated = JSON.parse(await read());
    assert.equal(updated.length, JSON.parse(saved).length);
    assert.equal(updated[0].name, '最新修改');
  });
}

test('cashier explicitly picks a same-name manual line for a partial refund and preserves exchanges', async t => {
  const page = await openShop(t);
  const field = name => page.getByLabel(name, { exact: true });
  await button(page, '新建销售单').click();
  const number = await field('订单编号').inputValue();
  for (const price of ['5', '12']) {
    await button(page, '添加商品').click();
    await field('商品名称').last().fill('同名短袖');
    await field('单价 (¥)').last().fill(price);
  }
  await field('数量').last().fill('2');
  await button(page, '确认成交').click();
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  await page.reload();
  await page.locator('[data-value="return"]').click();
  await field('原订单编号').fill(number);
  const pick = button(page, '从原单选品');
  assert.equal(await pick.count(), 1);
  const dialog = page.locator('#return-picker');
  const apply = button(page, '替换退回商品');
  const quantities = dialog.locator('input');
  await field('商品名称').last().fill('保留换入');
  const names = () => field('商品名称').evaluateAll(fields => fields.map(f => f.value));
  const before = await names();
  await pick.click();
  assert.equal(await quantities.count(), 2);
  assert.ok(await apply.isDisabled());
  await quantities.last().fill('1');
  await page.keyboard.press('Escape');
  assert.deepEqual(await names(), before);
  await button(page, '删除商品').first().click();
  await page.setViewportSize({ width: 375, height: 740 });
  await pick.click();
  assert.ok(await dialog.evaluate(d => d.scrollWidth <= d.clientWidth));
  await quantities.last().fill('3');
  assert.match(await dialog.getByRole('alert').textContent(), /可退数量/);
  assert.ok(await apply.isDisabled());
  await quantities.last().fill('1');
  assert.equal(await page.locator('#return-total').textContent(), '¥12.00');
  await apply.click();
  assert.equal(await field('商品名称').first().inputValue(), '同名短袖');
  assert.equal(await field('商品名称').last().inputValue(), '保留换入');
  await button(page, '删除商品').last().click();
  await button(page, '确认成交').click();
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  const [refund, sale] = await page.evaluate(() => JSON.parse(localStorage.getItem('moon-escpos.transactions.v1')));
  assert.deepEqual(refund.order.returned_items, [{ ...sale.order.items[1], qty: 1 }]);
  assert.deepEqual(refund.changes, []);
  await pick.click();
  assert.match(await dialog.textContent(), /原售 2 · 已退 1 · 可退 1/);
});

test('a stale return selection cannot replace a draft, a fresh exchange moves only catalog stock', async t => {
  const page = await openShop(t);
  await button(page, '新建销售单').click();
  const number = await page.getByLabel('订单编号', { exact: true }).inputValue();
  await button(page, '添加商品').click();
  await page.getByLabel('单价 (¥)', { exact: true }).fill('12');
  await button(page, '确认成交').click();
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  await page.locator('[data-value="return"]').click();
  await page.getByLabel('原订单编号').fill(number);
  await button(page, '删除商品').last().click();
  const scan = page.getByLabel('换入商品扫码');
  await scan.fill('ITEM-1');
  await scan.press('Enter');
  const pick = button(page, '从原单选品');
  const apply = button(page, '替换退回商品');
  const quantity = page.locator('#return-lines input');
  await pick.click();
  await quantity.fill('1');
  const other = await page.context().newPage();
  await other.goto(url);
  await button(other, '确认成交').click();
  await button(other, '确认入账').click();
  await other.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  await page.bringToFront();
  await apply.click();
  assert.match(await page.locator('#return-error').textContent(), /已变化/);
  await page.keyboard.press('Escape');
  assert.equal(await page.getByLabel('商品名称', { exact: true }).first().inputValue(), '纯棉T恤');
  await pick.click();
  await quantity.fill('1');
  await apply.click();
  await button(page, '确认成交').click();
  assert.equal(await page.locator('#checkout-net').textContent(), '¥238.00');
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  const row = await page.evaluate(() => JSON.parse(localStorage.getItem('moon-escpos.transactions.v1'))[0]);
  assert.deepEqual(row.changes, [{ sku: 'ITEM-1', before: 8, after: 7 }]);
  await pick.click();
  assert.ok(await quantity.isDisabled());
  assert.ok(await apply.isDisabled());
  assert.match(await page.locator('#return-error').textContent(), /全部退回/);
});

test('an out-of-range local date invalidates an open restore preview without altering the shop', async t => {
  const page = await openShop(t);
  await button(page, '确认成交').click();
  await button(page, '确认入账').click();
  await page.locator('#checkout-dialog').waitFor({ state: 'hidden' });
  const file = await page.evaluate(async () => {
    const { exportBackup } = await import('./backup.mjs');
    return JSON.parse(exportBackup(localStorage));
  });
  const before = await page.evaluate(() => JSON.stringify(localStorage));
  const choose = () => page.setInputFiles('#backup-file', {
    name: 'snapshot.json', mimeType: 'application/json', buffer: Buffer.from(JSON.stringify(file)),
  });
  await button(page, '备份与恢复').click();
  await choose();
  await page.locator('#backup-preview').waitFor();
  file.transactions[0].savedAt = Date.UTC(10001, 0, 1);
  await choose();
  await page.locator('#backup-error').filter({ hasText: /第 1 笔成交流水.*时间/ }).waitFor();
  assert.equal(await page.locator('#backup-apply').isVisible(), false);
  assert.equal(await page.evaluate(() => JSON.stringify(localStorage)), before);
});
