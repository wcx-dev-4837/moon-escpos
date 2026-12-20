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

test('another tab cannot download a partial checkout while inventory and ledger are being written', async t => {
  const writer = await openShop(t);
  const reader = await writer.context().newPage();
  await reader.goto(url);
  await button(reader, '备份与恢复').click();

  // Stage real checkout output, then pause between writes while holding the
  // application's writer lock. This avoids relying on delays or busy waiting.
  await writer.evaluate(async () => {
    const { exclusive } = await import('./storage.mjs');
    const { listProducts, addProduct, productKey } = await import('./catalog.mjs');
    const { previewCheckout } = await import('./store.mjs');
    const { default: examples } = await import('./examples.mjs');
    const items = [];
    addProduct(items, listProducts(localStorage)[0]);
    const writes = new Map();
    const staged = { getItem: key => localStorage.getItem(key), setItem: (k, v) => writes.set(k, v) };
    previewCheckout(staged, { template: 'sale', paper: '58mm',
      order: { ...examples.sale, items, discount_cents: 0 } }).apply();
    window.posting = exclusive(async () => {
      localStorage.setItem(productKey, writes.get(productKey));
      writes.delete(productKey);
      await new Promise(resolve => { window.finishPosting = resolve; });
      for (const [k, v] of writes) localStorage.setItem(k, v);
    });
  });
  await writer.waitForFunction(() => !!window.finishPosting);
  await reader.waitForFunction(() => JSON.parse(localStorage.getItem('moon-escpos.products.v1'))[0].stock === 7);
  const download = reader.waitForEvent('download');
  await button(reader, '下载备份').click();
  await writer.evaluate(() => { window.finishPosting(); return window.posting; });
  const file = JSON.parse(await readFile(await (await download).path(), 'utf8'));
  assert.equal(file.products[0].stock, 7);
  assert.equal(file.transactions.length, 1);
  assert.equal(file.orders.length, 1);
  assert.equal(file.transactions[0].changes[0].after, file.products[0].stock);
});
