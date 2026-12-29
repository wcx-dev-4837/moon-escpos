import { renderWithOptions } from './bridge.mjs';
import examples from './examples.mjs';
import { addProduct, cents, scanProduct } from './catalog.mjs';
import { priceReturn } from './store.mjs';
import { openReturnPicker, setupStore } from './store-ui.mjs';
import { exclusive } from './storage.mjs';
import { setupReconcile } from './reconcile-ui.mjs';
import { setupBackup } from './backup-ui.mjs';
import { openCatalog } from './catalog-ui.mjs';
import { connectUSB, connectSerial, sendJob } from './printer.mjs';
import { createId, listOrders, saveOrder, deleteOrder, parseImport, sameOrder } from './history.mjs';

const $ = selector => document.querySelector(selector);
const drafts = structuredClone(examples);
let template = 'sale';
let paper = '58mm';
let withLogo = false;
let beep = false;
let view = 'svg';
let zoom = 100;
let output;
let bytes;

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  const use = document.createElementNS(svg.namespaceURI, 'use');
  use.setAttribute('href', '#' + name);
  svg.append(use);
  svg.classList.add('icon');
  svg.setAttribute('aria-hidden', 'true');
  return svg;
}

function button(name, title, action, showText = false) {
  const node = element('button', 'quiet ' + name, showText ? title : '');
  node.prepend(icon(name));
  node.title = title;
  node.setAttribute('aria-label', title);
  node.onclick = action;
  return node;
}

function switchGroup(selector, change) {
  const buttons = $(selector).querySelectorAll('button');
  for (const node of buttons) {
    node.onclick = () => {
      for (const other of buttons) other.setAttribute('aria-pressed', String(node === other));
      change(node.dataset.value);
    };
  }
}

function section(name, title, action) {
  const node = element('section');
  const heading = element('h2', '', title);
  heading.prepend(icon(name));
  if (action) heading.append(action);
  node.append(heading);
  return node;
}

function input(data, key, title) {
  const money = key.endsWith('_cents');
  const time = ['time', 'shift_start', 'shift_end'].includes(key);
  const node = element('input');
  node.setAttribute('aria-label', title);
  node.maxLength = key === 'return_url' ? 512 : 100;
  const boundary = key === 'shift_start' || key === 'shift_end';
  node.required = !boundary && !['return_url', 'ean13_code', 'discount_label'].includes(key);
  if (time) {
    node.type = 'datetime-local';
    node.step = '1';
  }
  if (money) node.inputMode = 'decimal';
  if (key === 'qty') node.inputMode = 'numeric';
  const value = data[key];
  if (value != null) {
    node.value = money ? (value / 100).toFixed(2) : time ? value.replace(' ', 'T') : value;
  }
  node.oninput = () => {
    const raw = money || key === 'qty' ? node.value.trim() : node.value;
    if (money) data[key] = cents(raw);
    else if (key === 'qty') {
      data[key] = /^\d+$/.test(raw) && +raw > 0 && +raw <= 2147483647 ? +raw : null;
    } else if (boundary && !raw && !node.validity.badInput) {
      delete data[key];
    } else data[key] = time ? raw.replace('T', ' ') : raw;
    refresh();
  };
  if (money) node.onblur = () => {
    if (data[key] != null) node.value = (data[key] / 100).toFixed(2);
  };
  return node;
}

function fields(parent, data, labels) {
  const grid = element('div', 'fields');
  for (const [key, title] of Object.entries(labels)) {
    const label = element('label', '', title);
    const control = input(data, key, title);
    if (key === 'payment_method') {
      control.setAttribute('list', 'payments');
    }
    label.append(control);
    grid.append(label);
  }
  parent.append(grid);
}

function newSku() {
  // Keep the identifier on the receipt across saves, reloads and restores.
  // Its namespace is reserved in the catalog so a manual line is never stocked.
  return '~manual-' + createId().replaceAll('-', '').slice(-16).padStart(16, '0');
}

function items(parent, data, key, title, allowEmpty = false) {
  const rows = data[key];
  const block = section('shirt', title, button('plus', '添加商品', () => {
    const item = { sku: newSku(), name: '新商品', spec: '黑色/M', qty: 1, unit_price_cents: 0 };
    rows.push(item);
    const row = addRow(item);
    row.querySelector('input').select();
    refresh();
  }, true));
  function pick(product, scroll = true) {
    const item = addProduct(rows, product);
    const index = rows.indexOf(item);
    const row = list.children[index] || addRow(item);
    row.querySelector('.quantity input').value = item.qty;
    if (scroll) row.scrollIntoView({ block: 'nearest' });
    refresh();
    notify('已加入「' + title + '」 · ' + item.name + ' × ' + item.qty);
  }
  const choose = () => openCatalog(title, pick);
  if (template === 'sale') $('#catalog-open').onclick = choose;
  const heading = block.querySelector('h2');
  heading.insertBefore(button('box', '从库选品', choose, true), heading.lastChild);
  const scanner = element('form', 'scanner');
  const code = element('input');
  code.setAttribute('aria-label', title + '扫码');
  code.placeholder = '扫描条码或输入商品编号，回车加入';
  code.autocomplete = 'off';
  code.enterKeyHint = 'go';
  const submit = element('button', '', '加入');
  submit.setAttribute('aria-label', '扫码加入' + title);
  scanner.append(icon('scan'), code, submit);
  scanner.onsubmit = event => {
    event.preventDefault();
    try {
      pick(scanProduct(localStorage, code.value), false);
      code.value = '';
    } catch (e) {
      notify(e instanceof DOMException ? '无法访问商品库，请检查浏览器存储权限' : e.message, true);
    }
    code.focus();
    code.select();
  };
  block.append(scanner);
  if (template === 'return' && key === 'returned_items') {
    function replaceReturns(items) {
      rows.length = 0;
      list.replaceChildren();
      for (const item of items) {
        rows.push(item);
        addRow(item);
      }
      refresh();
      notify('已按原单实付重算退回商品，请核对后确认成交');
    }
    const chooseOriginal = element('button', 'quiet', '从原单选品');
    chooseOriginal.type = 'button';
    chooseOriginal.onclick = () => openReturnPicker(data, replaceReturns);
    const price = element('button', 'quiet', '按原单实付计算');
    price.type = 'button';
    price.onclick = () => {
      try {
        const invalid = validateFields();
        if (invalid) throw new Error(invalid);
        replaceReturns(priceReturn(localStorage, data));
      } catch (e) {
        notify(e.message, true);
      }
    };
    const tools = element('div', 'return-tools');
    tools.append(chooseOriginal, price);
    block.append(tools);
  }
  const labels = ['商品名称', '颜色 / 尺码', '数量', '单价 (¥)'];
  const head = element('div', 'item head');
  for (const title of labels) head.append(element('span', '', title));
  block.append(head);
  const list = element('div', 'items');
  block.append(list);
  parent.append(block);

  function addRow(item) {
    const row = element('div', 'item');
    const quantity = element('div', 'quantity');
    const count = input(item, 'qty', labels[2]);
    function step(delta) {
      count.value = Math.min(2147483647, Math.max(1, (item.qty || 0) + delta));
      count.oninput();
    }
    quantity.append(button('minus', '减少数量', () => step(-1)), count,
      button('plus', '增加数量', () => step(1)));
    row.append(input(item, 'name', labels[0]), input(item, 'spec', labels[1]), quantity,
      input(item, 'unit_price_cents', labels[3]), button('bin', '删除商品', () => {
        rows.splice(rows.indexOf(item), 1);
        row.remove();
        refresh();
      }));
    for (const [i, control] of [...row.children].slice(0, 4).entries()) {
      const field = element('div', 'cell');
      control.replaceWith(field);
      field.append(element('span', '', labels[i]), control);
    }
    list.append(row);
    return row;
  }
  rows.forEach(addRow);
  if (!allowEmpty) list.dataset.required = title;
}

function transactions(parent, order, key, title) {
  const rows = order[key];
  const sales = key === 'sales';
  const group = section(sales ? 'receipt' : 'exchange', title, button('plus', '添加记录', () => {
    const item = { sku: newSku(), name: '新商品', spec: '白色/M', qty: 1, unit_price_cents: 0 };
    const entry = { time: order.shift_start || order.shift_end || '', payment_method: '微信支付',
      ...(sales ? { items: [item], discount_cents: 0 } : { returned_items: [item], exchange_items: [] }) };
    rows.push(entry);
    const detail = addRecord(entry);
    detail.open = true;
    detail.scrollIntoView({ block: 'nearest' });
    refresh();
  }, true));
  parent.append(group);
  function addRecord(entry) {
    const detail = element('details');
    const summary = element('summary');
    function caption() {
      summary.textContent = (entry.time || '未填时间') + ' · ' + (entry.payment_method || '未填支付方式');
    }
    caption();
    detail.oninput = caption;
    detail.append(summary);
    fields(detail, entry, { time: '交易时间', payment_method: '支付方式' });
    if (sales) {
      items(detail, entry, 'items', '商品明细');
      fields(detail, entry, { discount_cents: '优惠金额 (¥)' });
    } else {
      items(detail, entry, 'returned_items', '退回商品');
      items(detail, entry, 'exchange_items', '换入商品', true);
    }
    detail.append(button('bin', '删除记录', () => {
      rows.splice(rows.indexOf(entry), 1);
      detail.remove();
      refresh();
    }, true));
    group.append(detail);
    return detail;
  }
  rows.forEach(addRecord);
}

function newSale() {
  const previous = drafts.sale;
  if (!sameOrder(previous, examples.sale) && !confirm('新建销售单会替换当前销售草稿，是否继续？')) return;
  drafts.sale = {
    ...previous, order_no: 'POS-' + Date.now(), items: [], discount_cents: 0,
    discount_label: '', ean13_code: '', return_url: '',
  };
  editor();
}

function editor() {
  $('#catalog-open').onclick = () => openCatalog();
  const parent = $('#fields');
  parent.replaceChildren();
  const data = drafts[template];
  const info = section('store', '门店信息',
    template === 'sale' ? button('plus', '新建销售单', newSale, true) : null);
  parent.append(info);
  fields(info, data, { store_name: '门店名称', cashier: '收银员' });
  if (template === 'zreport') {
    fields(info, data, { shift_start: '班次开始', shift_end: '班次结束' });
    transactions(parent, data, 'sales', '销售记录');
    transactions(parent, data, 'returns', '退换货记录');
  } else {
    fields(info, data, { order_no: '订单编号', payment_method: '支付方式' });
    if (template === 'sale') {
      items(parent, data, 'items', '商品明细');
      const extra = section('receipt', '结算与条码');
      fields(extra, data, { discount_label: '优惠名称', discount_cents: '优惠金额 (¥)',
        ean13_code: 'EAN-13 条码', return_url: '退换货二维码链接' });
      parent.append(extra);
    } else {
      fields(info, data, { original_order_no: '原订单编号' });
      items(parent, data, 'returned_items', '退回商品');
      items(parent, data, 'exchange_items', '换入商品', true);
    }
  }
  $('#canvas').scrollTo(0, 0);
  refresh();
}

function validateFields() {
  for (const node of document.querySelectorAll('#fields input')) {
    const value = node.value.trim();
    let message = '';
    if (node.validity.badInput) message = '请填写有效时间';
    else if (node.required && !value) message = '请填写' + node.getAttribute('aria-label');
    else if (node.inputMode === 'decimal' && cents(value) == null)
      message = '请输入 0 至 21474836.47 之间的金额，使用小数点时请填写一至两位小数';
    else if (node.inputMode === 'numeric' && (!/^\d+$/.test(value) || +value < 1 || +value > 2147483647))
      message = '数量必须为正整数，最大为 2147483647';
    else if (/[\x00-\x1f\x7f]/.test(node.value)) message = '请移除控制字符';
    node.setCustomValidity(message);
    if (message) {
      const detail = node.closest('details');
      if (detail) detail.open = true;
      return message;
    }
  }
  const empty = $('.items[data-required]:empty');
  if (empty) return empty.dataset.required + '至少需要一件商品';
}

function decodeHex(hex) {
  return Uint8Array.from(hex.split(' '), pair => parseInt(pair, 16));
}

function refresh() {
  const data = drafts[template];
  const error = validateFields();
  try {
    output = error ? { error } : JSON.parse(renderWithOptions(template, paper, JSON.stringify(data), withLogo, beep));
  } catch (e) {
    output = { error: '无法生成小票，请检查输入。' + e.message };
  }
  bytes = output.error ? null : decodeHex(output.hex);
  updateActions();
  $('#svg-download').disabled = $('#bin-download').disabled = !bytes;
  $('#status').textContent = bytes ? '实时渲染' : '检查输入';
  $('#status').classList.toggle('invalid', !bytes);
  $('#size').textContent = paper + ' · ' + (paper === '58mm' ? 32 : 48) + ' 列';
  $('#bytes').textContent = bytes ? bytes.length + ' bytes' : '';
  display();
}

function display() {
  const image = view === 'svg';
  const sheet = $('#sheet');
  const pre = $('pre');
  $('#zoom').hidden = !image;
  sheet.hidden = !image || !bytes;
  pre.hidden = image || !bytes;
  $('#error').hidden = !!bytes;
  if (!bytes) {
    $('#error').textContent = ({
      'an empty shift requires shift_start and shift_end': '空班次请填写班次开始和结束时间',
      'invalid shift interval or transaction outside shift': '请检查班次起止时间，所有交易时间都应在班次内',
      'sale discount must be between zero and the subtotal': template === 'sale' ? '优惠金额不能超过商品小计' : '销售记录的优惠金额不能超过商品小计',
      'sale discount requires discount_label': '请填写优惠名称',
      'EAN-13 requires 12 or 13 digits': '条码需为 12 或 13 位数字，也可以留空',
    })[output.error] || output.error;
  } else if (image) {
    $('#sheet img').src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(output.svg);
    resize();
  } else {
    pre.textContent = view === 'hex' ? output.hex.replace(/((?:[A-F0-9]{2} ){15}[A-F0-9]{2}) /g, '$1\n') : output[view];
  }
}

function resize(delta = 0) {
  zoom = Math.max(50, Math.min(180, zoom + delta));
  $('#sheet').style.width = (paper === '58mm' ? 288 : 416) * zoom / 100 + 'px';
  $('#scale').textContent = zoom + '%';
  $('#out').disabled = zoom === 50;
  $('#in').disabled = zoom === 180;
}

function download(format) {
  if (!bytes) return;
  const svg = format === 'svg';
  const blob = new Blob([svg ? output.svg : bytes], { type: svg ? 'image/svg+xml' : 'application/octet-stream' });
  downloadFile(blob, template + '-' + paper + '.' + format);
}

function downloadFile(blob, filename) {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(blob);
  link.download = filename;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 30000);
}

const titles = { sale: '销售单', return: '退换货单', zreport: '日结单' };
const printerDialog = $('#printer-dialog');
const historyDialog = $('#history-dialog');
let printer = null;
let connecting = false;
let job = null;
let noticeTimer;

function notify(text, warning = false) {
  const notice = $('#notice');
  notice.textContent = text;
  notice.hidden = false;
  notice.classList.toggle('warning', warning);
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => { notice.hidden = true; }, warning ? 8000 : 3500);
}

function snapshot() {
  return { template, paper, withLogo, beep, order: structuredClone(drafts[template]) };
}

async function store(record, prefix = '') {
  try {
    await exclusive(() => saveOrder(localStorage, record));
    notify(prefix + '已保存到历史订单');
  } catch (e) {
    const reason = e instanceof DOMException ? '请检查浏览器存储权限或剩余空间' : e.message;
    notify(prefix + '订单未保存。' + reason, true);
  }
}

function syncControls() {
  for (const node of document.querySelectorAll('#templates button, #widths button')) {
    node.setAttribute('aria-pressed', String([template, paper].includes(node.dataset.value)));
  }
  $('#with-logo').setAttribute('aria-pressed', String(withLogo));
  $('#beep-print').setAttribute('aria-pressed', String(beep));
}

function canReplaceDraft(type, order) {
  return sameOrder(drafts[type], examples[type]) || sameOrder(drafts[type], order) ||
    confirm('将替换当前' + titles[type] + '草稿，是否继续？');
}

function restore(record) {
  if (!canReplaceDraft(record.template, record.order)) return;
  drafts[record.template] = structuredClone(record.order);
  template = record.template;
  paper = record.paper;
  withLogo = Boolean(record.withLogo);
  beep = Boolean(record.beep);
  syncControls();
  historyDialog.close();
  editor();
  $('#editor').scrollTop = 0;
  $('#editor').scrollIntoView({ block: 'start' });
  notify('已打开' + titles[template] + '，请核对后再打印');
}

function showRecords() {
  const list = $('#records');
  list.replaceChildren();
  let records;
  try {
    records = listOrders(localStorage);
  } catch {
    list.append(element('p', 'warning', '无法读取历史订单，请检查本地数据与浏览器存储权限'));
    return;
  }
  const query = $('#search').value.trim().toLowerCase();
  for (const record of records) {
    const { order, template: type } = record;
    const title = order.order_no || (order.shift_start || '首笔交易') + ' 至 ' + (order.shift_end || '末笔交易');
    if (![titles[type], title, order.store_name, order.cashier].join(' ').toLowerCase().includes(query)) continue;
    const row = element('article');
    const info = element('div');
    info.append(element('strong', '', titles[type] + ' · ' + order.store_name),
      element('div', '', title), element('small', '',
        [new Date(record.savedAt).toLocaleString('zh-CN'), order.cashier, record.paper].join(' · ')));
    const open = element('button', '', '打开');
    open.onclick = () => restore(record);
    const remove = button('bin', '删除订单', async () => {
      if (!confirm('删除「' + title + '」的这份历史记录？已成交流水和库存不受影响。')) return;
      try {
        await exclusive(() => deleteOrder(localStorage, record.id, record));
      } catch (e) {
        alert('未能删除订单。' + (e instanceof DOMException ? '请检查浏览器存储权限' : e.message));
      }
      showRecords();
    });
    row.append(info, open, remove);
    list.append(row);
  }
  if (!list.children.length) list.append(element('p', 'empty', query ? '没有匹配的订单' : '暂无历史订单，点击「保存订单」即可添加'));
}

function updateActions() {
  $('#save').disabled = !bytes;
  $('#checkout-open').hidden = template === 'zreport';
  $('#checkout-open').disabled = !bytes || !!job;
  $('#json-export').disabled = !bytes;
  $('#print').disabled = connecting || !!job || (!!printer && !bytes);
  $('#print span').textContent = connecting ? '连接中…' : job ? '发送中…' : printer ? '打印小票' : '连接打印机';
  $('#device').hidden = !printer;
  $('#device').disabled = !!job;
  $('#options').hidden = !!printer;
  $('#connected').hidden = !printer;
  $('#device-name').textContent = printer?.name || '';
  $('#printer-heading span').textContent = printer ? '打印机已连接' : '连接打印机';
  $('#usb').disabled = $('#serial').disabled = connecting;
}

async function connect(open) {
  if (printer || connecting) return;
  $('#connection-error').hidden = true;
  connecting = true;
  updateActions();
  try {
    printer = await open();
    printerDialog.close();
    notify('已连接 ' + printer.name);
  } catch (error) {
    const message = error.name === 'NotFoundError' ? '已取消选择设备' :
      '连接失败，请检查接口、系统驱动或设备占用情况。' + error.message;
    $('#connection-error').textContent = message;
    $('#connection-error').hidden = false;
    if (!printerDialog.open) notify(message, true);
  } finally {
    connecting = false;
    updateActions();
  }
}

function disconnect() {
  const old = printer;
  printer = null;
  job?.abort();
  updateActions();
  old?.close().catch(() => {});
}

async function print() {
  if (job || connecting) return;
  if (!printer) {
    $('#connection-error').hidden = true;
    printerDialog.showModal();
    return;
  }
  if (!bytes || !output.printHex) return;
  const record = snapshot();
  const data = decodeHex(output.printHex);
  job = new AbortController();
  updateActions();
  try {
    await sendJob(printer, data, job.signal);
    await store(record, '已发送 ' + data.length + ' 字节，');
  } catch {
    disconnect();
    notify('发送中断，可能已部分打印。请核对出纸后再重新连接。', true);
  } finally {
    job = null;
    updateActions();
  }
}

for (const close of document.querySelectorAll('dialog .close')) {
  close.onclick = () => close.closest('dialog').close();
}
$('#licenses-open').onclick = () => $('#licenses').showModal();
$('#save').onclick = () => store(snapshot());
$('#history-open').onclick = () => {
  $('#search').value = '';
  showRecords();
  historyDialog.showModal();
  $('#search').focus();
};
$('#search').oninput = showRecords;
$('#print').onclick = print;
$('#device').onclick = () => printerDialog.showModal();
$('#disconnect').onclick = () => { disconnect(); printerDialog.close(); notify('已断开打印机'); };
$('#usb').hidden = !navigator.usb;
$('#serial-options').hidden = !navigator.serial;
if (!navigator.usb && !navigator.serial) {
  $('#support').textContent = '此浏览器无法直连设备。请使用桌面版 Chrome 或 Edge 打开 HTTPS 页面，或下载 BIN。';
}
$('#usb').onclick = () => connect(() => connectUSB(navigator.usb));
$('#serial').onclick = () => connect(() => connectSerial(navigator.serial, Number($('#baud').value)));
for (const api of [navigator.usb, navigator.serial]) {
  api?.addEventListener('disconnect', event => {
    if (printer && printer.device === (event.device ?? event.target)) {
      disconnect();
      notify('打印机已断开，请检查设备连接', true);
    }
  });
}
window.addEventListener('pagehide', disconnect);

switchGroup('#templates', value => { template = value; editor(); });
switchGroup('#widths', value => { paper = value; refresh(); });
switchGroup('#views', value => { view = value; $('#canvas').scrollTo(0, 0); display(); });
$('#with-logo').onclick = () => { withLogo = !withLogo; syncControls(); refresh(); };
$('#beep-print').onclick = () => { beep = !beep; syncControls(); refresh(); };
$('#json-export').onclick = () => {
  if (!bytes) return;
  const blob = new Blob([JSON.stringify(drafts[template], null, 2) + '\n'], { type: 'application/json' });
  downloadFile(blob, template + '-order.json');
};
$('#json-import').onclick = () => { $('#json-file').value = ''; $('#json-file').click(); };
$('#json-file').onchange = async event => {
  const [file] = event.target.files;
  if (!file) return;
  try {
    const { template: matched, order: parsed } = parseImport(await file.text(), paper);
    if (!canReplaceDraft(matched, parsed)) return;
    drafts[matched] = parsed;
    template = matched;
    syncControls();
    editor();
    notify('已导入' + titles[matched] + ' JSON');
  } catch {
    notify('无法导入 JSON，请确认文件为合法的销售单、退换货单或日结单数据', true);
  }
};
$('#restore').onclick = () => { drafts[template] = structuredClone(examples[template]); editor(); };
$('#out').onclick = () => resize(-10);
$('#in').onclick = () => resize(10);
$('#scale').onclick = () => resize(100 - zoom);
$('#svg-download').onclick = () => download('svg');
$('#bin-download').onclick = () => download('bin');
setupStore(snapshot, notify, downloadFile);
setupBackup(notify, downloadFile);
setupReconcile(downloadFile, order => {
  if (!canReplaceDraft('zreport', order)) return false;
  drafts.zreport = order;
  template = 'zreport';
  syncControls();
  editor();
  $('#editor').scrollTop = 0;
  historyDialog.close();
  notify('已生成日结草稿，请核对记录再保存或打印');
  return true;
});
editor();
