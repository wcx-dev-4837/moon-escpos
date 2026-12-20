// Run after node web/build.mjs. Test the module that will actually be deployed.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import test from 'node:test';
import { render, renderWithOptions } from '../_build/site/bridge.mjs';
import examples from '../_build/site/examples.mjs';

execFileSync('moon', ['build', 'cmd/main', '--target', 'js', '--release'], { stdio: 'inherit' });
for (const template of ['sale', 'return', 'zreport']) {
  const order = JSON.stringify(examples[template]);
  for (const paper of ['58mm', '80mm']) {
    test(template + ' ' + paper + ' matches CLI', () => {
      const result = JSON.parse(render(template, paper, order));
      for (const format of ['svg', 'text', 'hex', 'disasm']) {
        const cli = execFileSync(process.execPath, [
          '_build/js/release/build/cmd/main/main.js', '--template', template,
          '--paper', paper, '--order-json', order, '--format', format,
        ], { encoding: 'utf8' });
        assert.equal(result[format], cli.replace(/\r?\n$/, ''), format);
      }
      assert.match(result.hex, /^1B 40(?: [0-9A-F]{2})+$/);
    });
  }
}

test('renderWithOptions matches CLI --logo and --beep flags', () => {
  const order = JSON.stringify(examples.sale);
  const result = JSON.parse(renderWithOptions('sale', '58mm', order, true, true));
  for (const format of ['svg', 'text', 'hex', 'disasm']) {
    const cli = execFileSync(process.execPath, [
      '_build/js/release/build/cmd/main/main.js', '--template', 'sale',
      '--paper', '58mm', '--order-json', order, '--logo', '--beep', '--format', format,
    ], { encoding: 'utf8' });
    assert.equal(result[format], cli.replace(/\r?\n$/, ''), format);
  }
  assert.match(result.disasm, /RASTER Normal/);
  assert.match(result.disasm, /BEEP count=2 duration=2/);
});

test('rejects invalid parameters, JSON, retail data and barcodes', () => {
  const invalid = [
    ['other', '58mm', '{}'],
    ['sale', '32', JSON.stringify(examples.sale)],
    ['sale', '58mm', '{'],
    ['return', '80mm', JSON.stringify({ ...examples.return, returned_items: [] })],
    ['sale', '58mm', JSON.stringify({ ...examples.sale, ean13_code: 'abc' })],
    ['sale', '58mm', JSON.stringify({ ...examples.sale, items: [] })],
    ['sale', '80mm', JSON.stringify({ ...examples.sale, discount_cents: 999999 })],
    ['sale', '80mm', JSON.stringify({ ...examples.sale, discount_label: '   ' })],
    ['sale', '58mm', JSON.stringify({ ...examples.sale, store_name: '' })],
  ];
  for (const args of invalid) {
    const result = JSON.parse(render(...args));
    assert.ok(result.error);
    assert.equal(result.hex, undefined);
  }
});

test('custom CLI sale does not send a barcode or return URL from the demo order', () => {
  const disasm = execFileSync(process.execPath, [
    '_build/js/release/build/cmd/main/main.js', '--item', 'A,L,1,10', '--order-no', 'ORD-999',
    '--format', 'disasm',
  ], { encoding: 'utf8' });
  assert.match(disasm, /ORD-999/);
  assert.doesNotMatch(disasm, /QR_STORE|BARCODE Ean13/);
});
