import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import * as backup from '../_build/site/backup.mjs';
import { previewCheckout, transactionKey, memberKey, transactions, report } from '../_build/site/store.mjs';
import { pendingKey } from '../_build/site/storage.mjs';

const fixture = readFileSync(new URL('./fixtures/v031-overrefund.json', import.meta.url), 'utf8');
const localAudit = db => backup.reviewCapturedLedger(backup.captureLedger(db));
function memory(entries = {}) {
  const data = new Map(Object.entries(entries));
  return { getItem: k => data.get(k) ?? null, setItem: (k,v) => data.set(k,v),
    removeItem: k => data.delete(k), dump: () => Object.fromEntries(data) };
}

test('v0.3.1 over-refund is reviewable without allowing a full export or restore', () => {
  const raw = JSON.stringify(JSON.parse(fixture).transactions, null, 2);
  const db = memory({ [transactionKey]: raw, [memberKey]: 'private-directory' });
  const before = db.dump();
  const file = localAudit(db);
  assert.equal(file.format, 'moon-escpos.refund-audit');
  assert.equal(file.rawTransactions, raw);
  assert.ok(!JSON.stringify(file).includes('private-directory'));
  assert.deepEqual(file.excess, [{ store:'月光服饰', original_no:'POS-20261209-018',
    sku:'ts-m-wht', refund_nos:['RT-20261210-003'], limit_cents:'800',
    refunded_cents:'1000', excess_cents:'200' }]);
  assert.deepEqual(backup.reviewBackupRefunds(fixture).excess, file.excess);
  assert.deepEqual(db.dump(), before);
  assert.throws(() => backup.exportBackup(memory({ [transactionKey]: raw })), /可退金额/);
  for (const mode of ['merge','replace']) {
    const dest = memory();
    assert.throws(() => backup.previewRestore(dest, fixture, mode), /可退金额/);
    assert.throws(() => backup.previewRestore(dest, JSON.stringify(file), mode), /核对/);
    assert.throws(() => backup.previewRestore(dest, JSON.stringify({ ...file, format:'moon-escpos.backup', version:2 }), mode));
    assert.deepEqual(dest.dump(), {});
  }
});

test('rejected legacy ledgers identify the affected rows or SKU without changing the source', () => {
  const file = JSON.parse(fixture);
  const [refund, sale] = file.transactions;
  const second = { ...refund, id: 'R2', order: { ...refund.order, order_no: 'R2' } };
  const padded = { ...sale, id: 'S2', order: { ...sale.order, order_no: '\u3000' + sale.order.order_no } };
  for (const [rows, reason] of [
    [[sale, refund, padded], /第 1 .*第 3 .*月光服饰.*POS-20261209-018.*单号重复/],
    [[sale, { ...refund, id: sale.id }], /第 1 .*第 2 .*记录编号重复/],
    [[sale, refund, second], /月光服饰.*POS-20261209-018.*ts-m-wht.*可退数量.*累计 2 件.*原售 1 件/],
    [[{ ...refund, memberId: 'other' }, sale], /月光服饰.*RT-20261210-003.*POS-20261209-018.*会员/],
  ]) {
    const db = memory({ [transactionKey]: JSON.stringify(rows) });
    const raw = JSON.stringify({ ...file, transactions: rows });
    const before = db.dump();
    assert.throws(() => localAudit(db), reason);
    assert.throws(() => backup.reviewBackupRefunds(raw), reason);
    assert.throws(() => backup.previewRestore(db, raw, 'replace'), reason);
    assert.deepEqual(db.dump(), before);
  }
});

test('clean legacy file restores normally and unknown original is never treated as verified', () => {
  const file = JSON.parse(fixture);
  file.transactions[0].order.returned_items[0].unit_price_cents = 800;
  const db = memory();
  backup.previewRestore(db, JSON.stringify(file)).apply();
  assert.equal(report(transactions(db)).net, 0n);
  assert.deepEqual(backup.reviewBackupRefunds(backup.exportBackup(db)).excess, []);
  file.transactions.pop();
  const review = backup.reviewBackupRefunds(JSON.stringify(file));
  assert.equal(review.unmatched[0].refund_no, 'RT-20261210-003');
  assert.equal(review.excess.length, 0);
});

test('audit refuses incomplete snapshots, corrupted ledger and unsafe numbers', () => {
  assert.throws(() => localAudit(memory({ [pendingKey]: '1' })), /写入/);
  assert.throws(() => localAudit(memory({ [transactionKey]: '{' })), /JSON/);
  assert.throws(() => backup.reviewBackupRefunds(fixture.replace('"qty": 1', '"qty": 1.0000000000000001')), /JSON/);
  const file = JSON.parse(fixture);
  assert.throws(() => backup.reviewBackupRefunds(JSON.stringify({ ...file, transactions: undefined })));
  file.transactions[0].order.returned_items[0].qty = 3;
  assert.throws(() => backup.reviewBackupRefunds(JSON.stringify(file)), /可退数量/);
  assert.throws(() => backup.reviewBackupRefunds(backup.exportBackup(memory(), 'products')), /完整备份/);
});

test('concurrent refund previews cannot both post against one remaining unit', () => {
  const [refund, sale] = JSON.parse(fixture).transactions;
  const db = memory({ [transactionKey]: JSON.stringify([sale]) });
  refund.order.returned_items[0].unit_price_cents = 500;
  const first = previewCheckout(db, refund);
  refund.order.order_no = 'R2';
  const second = previewCheckout(db, refund);
  first.apply();
  const before = db.dump();
  assert.throws(() => second.apply(), /变化/);
  assert.throws(() => previewCheckout(db, refund), /可退数量/);
  assert.deepEqual(db.dump(), before);
});

test('a known legacy excess stays reviewable without blocking an unrelated valid sale', () => {
  const ledger = JSON.parse(fixture).transactions;
  const db = memory({ [transactionKey]: JSON.stringify(ledger) });
  const snapshot = { template: 'sale', paper: '58mm', order: { ...ledger[1].order, order_no: 'OTHER' } };
  previewCheckout(db, snapshot).apply();
  assert.deepEqual(transactions(db).slice(1), ledger);
  assert.equal(localAudit(db).excess[0].excess_cents, '200');
  assert.throws(() => backup.exportBackup(db), /可退金额/);
});
