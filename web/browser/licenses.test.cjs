const { test } = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { homedir } = require('node:os');
const { join } = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright-core');

const core = join(process.env.MOON_HOME || join(homedir(), '.moon'), 'lib', 'core');
const originals = ['LICENSE', join(core, 'LICENSE'), join(core, 'NOTICE')];
const normalize = text => text.replaceAll('\r\n', '\n').trim();

test('the designer and both demos expose complete licenses, even offline', async t => {
  const browser = await chromium.launch({ channel: 'chrome' });
  t.after(() => browser.close());
  for (const entry of ['site/index.html', 'site/demo.html', 'demo.html']) {
    await t.test(entry, async t => {
      const offline = entry === 'demo.html';
      const page = await browser.newPage({ offline, viewport: { width: 360, height: 760 } });
      t.after(() => page.close());
      page.setDefaultTimeout(8000);
      const requests = [];
      page.on('request', r => { if (!r.isNavigationRequest()) requests.push(r.url()); });
      if (!offline) {
        await page.route('**/*', route => {
          const { origin, pathname } = new URL(route.request().url());
          if (origin !== 'https://receipt.test' || !/^\/[\w.-]+$/.test(pathname)) return route.abort();
          return route.fulfill({ path: '_build/site' + pathname });
        });
      }
      await page.goto(offline ? pathToFileURL('_build/demo.html').href : 'https://receipt.test/' + entry.slice(5));
      const open = page.getByRole('button', { name: '开源许可', exact: true });
      assert.ok(await open.isVisible(), 'license control missing');
      await open.click();
      const dialog = page.getByRole('dialog', { name: '开源许可' });
      assert.ok(await dialog.isVisible());
      for (const section of await dialog.locator('details').all()) {
        if (await section.getAttribute('open') === null) await section.locator('summary').click();
      }
      const visible = normalize(await dialog.innerText());
      for (const file of originals) {
        assert.ok(visible.includes(normalize(readFileSync(file, 'utf8'))), 'missing full text of ' + file);
      }
      assert.ok(await dialog.evaluate(el => el.scrollWidth <= el.clientWidth));
      await page.getByRole('button', { name: '关闭许可' }).click();
      assert.ok(await dialog.isHidden());
      if (offline) assert.deepEqual(requests, []);
    });
  }
});
