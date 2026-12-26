import assert from 'node:assert/strict';
import test from 'node:test';
import examples from '../_build/site/examples.mjs';
import { previewCheckout, report, transactions } from '../_build/site/store.mjs';
import { render } from '../_build/site/bridge.mjs';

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
