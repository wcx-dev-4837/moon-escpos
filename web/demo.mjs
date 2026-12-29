import examples from './examples.mjs';
import { saveProduct } from './catalog.mjs';
import { previewCheckout, report, returnChoices, transactions } from './store.mjs';
import { exportBackup, previewRestore } from './backup.mjs';
import { sameOrder } from './history.mjs';
import { money, movement, settle } from './reconcile.mjs';

// The demo never opens the cashier's storage. Every option change replays
// the same two events in a new shop, without appending to a previous run.
function emptyShop() {
  const data = new Map();
  return {
    getItem: key => data.get(key) ?? null,
    setItem: (key, value) => data.set(key, value),
    removeItem: key => data.delete(key),
  };
}

export function createDemo(discount = 2000, exchange = true) {
  const db = emptyShop();
  const order = { ...structuredClone(examples.sale), discount_cents: discount,
    discount_label: discount === 2280 ? '整单九折' : '整单立减' };
  const afterSale = structuredClone(examples.return);
  afterSale.order_no = 'RT-20261209-019';
  const items = [...order.items, ...afterSale.exchange_items];
  const stock = [8, 4, 6];
  for (const [i, item] of items.entries()) {
    const [color, size] = item.spec.split('/');
    saveProduct(db, { sku: item.sku, name: item.name, color, size, barcode: '',
      price: money(BigInt(item.unit_price_cents)), stock: String(stock[i]) });
  }

  function post(template, order, hour) {
    const row = previewCheckout(db, { template, order, paper: '58mm' })
      .apply('', new Date(2026, 11, 9, hour, 0).getTime());
    return { ...row, ...movement(row) };
  }
  const sale = post('sale', order, 10);
  const choices = returnChoices(db, afterSale);
  const quantities = choices.lines.map(line => line.sku === order.items[0].sku ? 1 : 0);
  afterSale.returned_items = choices.quote(quantities).items;
  if (!exchange) afterSale.exchange_items = [];
  const refund = post('return', afterSale, 14);
  const ledger = transactions(db).reverse();
  const shift = { ...settle(ledger), template: 'zreport' };

  function verify() {
    const restored = emptyShop();
    const backup = exportBackup(db);
    previewRestore(restored, backup, 'replace').apply();
    const before = JSON.parse(backup);
    const after = JSON.parse(exportBackup(restored));
    const { net } = report(after.transactions);
    if (net !== shift.net || !['orders', 'transactions', 'members', 'products'].every(
      key => sameOrder(before[key], after[key]))) {
      throw new Error('恢复后的流水、库存或净额不一致');
    }
    return { count: after.transactions.length, net };
  }
  return { sale, refund, shift, verify };
}
