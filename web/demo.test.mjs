import assert from 'node:assert/strict';
import test from 'node:test';
import examples from '../_build/site/examples.mjs';
import { previewCheckout, report, transactions } from '../_build/site/store.mjs';
import { render } from '../_build/site/bridge.mjs';
import { createDemo } from '../_build/site/demo.mjs';

test('the sample sale and exchange post together at the actual discounted price', () => {
  const data = new Map();
  const db = { getItem: k => data.get(k) ?? null, setItem: (k, v) => data.set(k, v), removeItem: k => data.delete(k) };
  for (const template of ['sale', 'return']) {
    previewCheckout(db, { template, paper: '58mm', order: examples[template] }).apply();
  }
  const [refund, sale] = transactions(db);
  assert.equal(refund.order.original_order_no, sale.order.order_no);
  assert.equal(refund.order.store_name, sale.order.store_name);
  // The 2000-cent discount allocates 605 to the shirt and 1395 to the hoodie.
  const summary = report([refund, sale]);
  assert.equal(summary.returned, 6295n);
  assert.equal(summary.exchanged, 5990n);
  assert.equal(summary.net, 20495n);
});

test('the independent shift example refunds one discounted shirt from the WeChat sale', () => {
  const report = examples.zreport;
  const output = JSON.parse(render('zreport', '58mm', JSON.stringify(report)));
  assert.match(output.text, /微信支付\s+632\.85/);
  assert.match(output.text, /RMB 1328\.85/);
});

test('demo uses matching sale, refund, inventory and shift for each selectable path', () => {
  const original = structuredClone(examples);
  for (const [discount, exchange, paid, returned, payout, net] of [
    [2000, true, 20800n, 6295n, 305n, 20495n],
    [2280, true, 20520n, 6210n, 220n, 20300n],
    [2000, false, 20800n, 6295n, 6295n, 14505n],
    [2280, false, 20520n, 6210n, 6210n, 14310n],
  ]) {
    const { sale, refund, shift, verify } = createDemo(discount, exchange);
    assert.equal(sale.net, paid);
    assert.equal(refund.returned, returned);
    assert.equal(refund.net, -payout);
    assert.equal(shift.net, net);
    assert.equal(refund.order.returned_items[0].sku, sale.order.items[0].sku);
    assert.equal(refund.order.exchange_items.length, exchange ? 1 : 0);
    assert.deepEqual(sale.changes.map(c => [c.before, c.after]), [[8, 7], [4, 3]]);
    assert.deepEqual(refund.changes.map(c => [c.before, c.after]), exchange ? [[7, 8], [6, 5]] : [[7, 8]]);
    for (const row of [sale, refund, shift]) {
      for (const width of ['58mm', '80mm']) {
        const result = JSON.parse(render(row.template, width, JSON.stringify(row.order)));
        assert.equal(result.error, undefined);
        assert.match(result.svg, /^<svg/);
        assert.match(result.disasm, /CUT/);
        assert.doesNotMatch(result.disasm, /PULSE_DRAWER/);
      }
    }
    assert.deepEqual(verify(), { count: 2, net });
  }
  assert.deepEqual(examples, original);
});
