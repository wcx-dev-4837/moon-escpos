// Exercise the same static modules as the browser, without requesting hardware.
import assert from 'node:assert/strict';
import test from 'node:test';
import { connectUSB, connectSerial, sendJob } from '../_build/site/printer.mjs';
import { saveOrder, listOrders, deleteOrder, parseImport } from '../_build/site/history.mjs';
import { render } from '../_build/site/bridge.mjs';
import examples from '../_build/site/examples.mjs';

function fakeUSB() {
  const calls = [];
  const alt = { alternateSetting: 2, interfaceClass: 7, endpoints: [
    { type: 'bulk', direction: 'in', endpointNumber: 2 },
    { type: 'bulk', direction: 'out', endpointNumber: 5 },
  ] };
  const device = {
    configurations: [{ configurationValue: 3, interfaces: [
      { interfaceNumber: 4, alternate: { alternateSetting: 0 }, alternates: [alt] },
    ] }],
    async transferOut(number, chunk) {
      calls.push(['send', number, chunk.length]);
      return { status: 'ok', bytesWritten: chunk.length };
    },
  };
  for (const name of ['open', 'selectConfiguration', 'claimInterface', 'selectAlternateInterface',
    'releaseInterface', 'close']) device[name] = async (...args) => calls.push([name, ...args]);
  return { calls, device, requestDevice: async () => device };
}

test('USB selects the printer bulk OUT endpoint and sends ordered blocks', async () => {
  const usb = fakeUSB();
  const printer = await connectUSB(usb);
  await sendJob(printer, new Uint8Array(2050), new AbortController().signal);
  await printer.close();
  assert.deepEqual(usb.calls, [
    ['open'], ['selectConfiguration', 3], ['claimInterface', 4], ['selectAlternateInterface', 4, 2],
    ['send', 5, 1024], ['send', 5, 1024], ['send', 5, 2], ['releaseInterface', 4], ['close'],
  ]);
});

test('USB releases an incompatible device and rejects incomplete writes', async () => {
  const unsupported = fakeUSB();
  unsupported.device.configurations = [];
  await assert.rejects(connectUSB(unsupported), /端点/);
  assert.deepEqual(unsupported.calls, [['open'], ['close']]);
  for (const result of [{ status: 'ok', bytesWritten: 0 }, { status: 'stall', bytesWritten: 1 }]) {
    const usb = fakeUSB();
    usb.device.transferOut = async () => result;
    const printer = await connectUSB(usb);
    await assert.rejects(printer.write(Uint8Array.of(1)), /未完整/);
    await printer.close();
  }
});

test('serial uses the selected speed and releases the stream on failure', async () => {
  const port = {
    open: async options => assert.equal(options.baudRate, 115200),
    writable: new WritableStream({ write() { throw new Error('unplugged'); } }),
    close: async () => assert.equal(port.writable.locked, false),
  };
  const printer = await connectSerial({ requestPort: async () => port }, 115200);
  await assert.rejects(printer.write(Uint8Array.of(1)), /unplugged/);
  await printer.close();
  port.writable = null;
  await assert.rejects(printer.write(Uint8Array.of(1)), /不可用/);
});

test('disconnect or timeout stops a job without retry', async () => {
  const controller = new AbortController();
  let writes = 0;
  const printer = { write() { writes++; controller.abort(); } };
  await assert.rejects(sendJob(printer, new Uint8Array(4096), controller.signal), /abort/i);
  assert.equal(writes, 1);
  const stalled = { write: () => new Promise(() => {}) };
  await assert.rejects(sendJob(stalled, Uint8Array.of(1), new AbortController().signal, 5), /超时/);
});

test('direct printing omits drawer pulses while preserving the original BIN', () => {
  for (const type of ['sale', 'return']) {
    const order = { ...examples[type], payment_method: '现金' };
    const result = JSON.parse(render(type, '58mm', JSON.stringify(order)));
    assert.match(result.disasm, /PULSE_DRAWER/);
    assert.equal(result.hex, result.printHex + result.hex.slice(-15));
    assert.match(result.hex.slice(-15), /^ 1B 70 /);
  }
  for (const [type, order] of Object.entries(examples)) {
    const result = JSON.parse(render(type, '80mm', JSON.stringify(order)));
    assert.equal(result.printHex, result.hex);
  }
});

function memory() {
  const values = new Map();
  return { getItem: key => values.get(key), setItem: (key, value) => values.set(key, value) };
}

test('history round trips all templates, keeps different versions and deletes by id', () => {
  const storage = memory();
  for (const [template, order] of Object.entries(examples)) {
    const snapshot = { template, paper: '80mm', order };
    saveOrder(storage, snapshot);
    saveOrder(storage, snapshot);
    assert.deepEqual(listOrders(storage)[0].order, order);
  }
  assert.equal(listOrders(storage).length, 3);
  saveOrder(storage, { template: 'sale', paper: '58mm', order: examples.sale });
  const records = listOrders(storage);
  assert.equal(records.length, 4);
  deleteOrder(storage, records[1].id);
  assert.deepEqual(listOrders(storage), records.filter((_, index) => index !== 1));
});

test('history keeps 100 recent snapshots and refuses to overwrite malformed data', () => {
  const storage = memory();
  const record = { template: 'sale', paper: '58mm', order: { ...examples.sale } };
  for (let n = 0; n < 101; n++) {
    record.order.order_no = String(n);
    saveOrder(storage, record);
  }
  const records = listOrders(storage);
  assert.equal(records.length, 100);
  assert.equal(records.at(-1).order.order_no, '1');
  storage.getItem = () => JSON.stringify([{ ...records[0], order: { items: [] } }]);
  assert.throws(() => saveOrder(storage, record), /格式异常/);
});

test('history validates orders even when optional arrays are empty or sample arrays are emptied', () => {
  const storage = memory();
  const savedExchange = examples.return.exchange_items;
  examples.return.exchange_items = [];
  try {
    const withExchange = {
      template: 'return',
      paper: '58mm',
      order: { ...examples.return, exchange_items: savedExchange },
    };
    saveOrder(storage, withExchange);
    assert.deepEqual(listOrders(storage)[0].order, withExchange.order);
  } finally {
    examples.return.exchange_items = savedExchange;
  }
});

test('shift JSON with optional boundaries stays editable after save and reload', () => {
  const storage = memory();
  const check = (type, order) => JSON.parse(render(type, '58mm', JSON.stringify(order)));
  for (const shift_start of [undefined, null, '']) {
    const raw = JSON.stringify({ ...examples.zreport, shift_start, shift_end: undefined });
    const parsed = parseImport(raw);
    assert.equal(parsed.template, 'zreport');
    assert.ok(!('shift_start' in parsed.order) && !('shift_end' in parsed.order));
    saveOrder(storage, { ...parsed, paper: '58mm' });
    const { template, order } = listOrders(storage)[0];
    assert.match(check(template, order).text, /09:35/);
    order.sales[0].time = '2026-12-10 08:55';
    assert.match(check(template, order).text, /08:55/);
  }
  assert.equal(listOrders(storage).length, 1);
  assert.throws(() => parseImport(JSON.stringify({ ...examples.zreport,
    sales: [], returns: [], shift_end: undefined })));
});

test('invalid JSON orders fail before the draft is replaced', () => {
  for (const order of [{ ...examples.sale, discount_cents: 999999 },
    { ...examples.sale, items: [] }, { ...examples.return, returned_items: [] }]) {
    assert.throws(() => parseImport(JSON.stringify(order), '80mm'));
  }
});

test('unplug interrupts a pending printer write without waiting for its timeout', async () => {
  const controller = new AbortController();
  const printer = { write: () => new Promise(() => {}) };
  const job = sendJob(printer, Uint8Array.of(1), controller.signal, 500);
  controller.abort();
  await assert.rejects(job, { name: 'AbortError' });
});

test('history ignores JSON field order but preserves the order of items', () => {
  const storage = memory();
  const snapshot = { template: 'sale', paper: '58mm', order: examples.sale };
  const reversed = obj => Object.fromEntries(Object.entries(obj).reverse());
  saveOrder(storage, snapshot);
  const order = reversed(snapshot.order);
  order.items = order.items.map(reversed);
  saveOrder(storage, { ...snapshot, order });
  assert.equal(listOrders(storage).length, 1);
  order.items.reverse();
  saveOrder(storage, { ...snapshot, order });
  assert.equal(listOrders(storage).length, 2);
});

test('an invalid snapshot cannot make previously saved orders unreadable', () => {
  const storage = memory();
  const record = { template: 'sale', paper: '58mm', order: examples.sale };
  saveOrder(storage, record);
  const original = listOrders(storage);
  for (const changes of [{ paper: 'other' }, { order: { items: [] } }, { beep: 'yes' }]) {
    assert.throws(() => saveOrder(storage, { ...record, ...changes }));
    assert.deepEqual(listOrders(storage), original);
  }
});

test('file imports reject duplicate quantities before JSON parsing discards them', () => {
  for (const order of Object.values(examples)) {
    assert.deepEqual(parseImport(JSON.stringify(order)).order, order);
    const raw = JSON.stringify(order).replace('"qty":', '"qty":99,"qty":');
    assert.throws(() => parseImport(raw));
  }
});

test('order import checks exact numeric tokens before rounding, including underflow', () => {
  const raw = JSON.stringify(examples.sale);
  for (const token of ['1.0000000000000001', '0.99999999999999999', '10000000000000001e-16']) {
    assert.throws(() => parseImport(raw.replace('"qty":1', '"qty":' + token)));
  }
  assert.throws(() => parseImport(raw.replace('"discount_cents":2000', '"discount_cents":1e-500')));
  for (const token of ['1.0', '10e-1', '0.01E+2', '1.000e0']) {
    assert.deepEqual(parseImport(raw.replace('"qty":1', '"qty":' + token)).order, examples.sale);
  }
});
