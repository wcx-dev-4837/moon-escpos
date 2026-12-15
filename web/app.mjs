import { render } from './bridge.mjs';
import examples from './examples.mjs';

const $ = selector => document.querySelector(selector);
const drafts = structuredClone(examples);
let template = 'sale';
let paper = '58mm';
let view = 'svg';
let zoom = 100;
let output;
let bytes;
let nextItem = 1;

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

// Keep temporarily incomplete numbers in the form. Never round money with float * 100.
function cents(value) {
  if (!/^\d+(\.\d{0,2})?$/.test(value)) return null;
  const [whole, part = ''] = value.split('.');
  const amount = Number(whole + part.padEnd(2, '0'));
  return amount <= 2147483647 ? amount : null;
}

function input(data, key, title) {
  const money = key.endsWith('_cents');
  const time = ['time', 'shift_start', 'shift_end'].includes(key);
  const node = element('input');
  node.setAttribute('aria-label', title);
  node.maxLength = key === 'return_url' ? 512 : 100;
  node.required = !['return_url', 'ean13_code', 'discount_label'].includes(key);
  if (time) node.type = 'datetime-local';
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

function items(parent, data, key, title, allowEmpty = false) {
  const rows = data[key];
  const block = section('shirt', title, button('plus', '添加商品', () => {
    const item = { sku: 'ITEM-' + nextItem++, name: '新商品', spec: '黑色/M', qty: 1, unit_price_cents: 0 };
    rows.push(item);
    const row = addRow(item);
    row.querySelector('input').select();
    refresh();
  }, true));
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
    const item = { sku: 'ITEM-' + nextItem++, name: '新商品', spec: '白色/M', qty: 1, unit_price_cents: 0 };
    const entry = { time: order.shift_start, payment_method: '微信支付',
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
      summary.textContent = entry.time + ' · ' + entry.payment_method;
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

function editor() {
  const parent = $('#fields');
  parent.replaceChildren();
  const data = drafts[template];
  const info = section('store', '门店信息');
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

function validate(order) {
  for (const node of document.querySelectorAll('#fields input')) {
    const value = node.value.trim();
    let message = '';
    if (node.required && !value) message = '请填写' + node.getAttribute('aria-label');
    else if (node.inputMode === 'decimal' && cents(value) == null)
      message = '请输入 0 至 21474836.47 之间的金额，最多两位小数';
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
  if (template === 'sale') {
    // The discount is a non-negative Int32, so larger totals always cover it.
    const total = order.items.reduce((sum, item) => sum + item.qty * item.unit_price_cents, 0);
    if (order.discount_cents > total) return '优惠金额不能超过商品小计';
    if (order.discount_cents && !order.discount_label.trim()) return '请填写优惠名称';
    if (order.ean13_code && !/^\d{12,13}$/.test(order.ean13_code)) return '条码需为 12 或 13 位数字，也可以留空';
  }
}

function refresh() {
  const data = drafts[template];
  const error = validate(data);
  try {
    output = error ? { error } : JSON.parse(render(template, paper, JSON.stringify(data)));
  } catch (e) {
    output = { error: '无法生成小票，请检查输入。' + e.message };
  }
  bytes = output.error ? null : Uint8Array.from(output.hex.split(' '), pair => parseInt(pair, 16));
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
      'invalid shift interval or transaction outside shift': '请检查班次起止时间，所有交易时间都应在班次内',
      'sale discount must be between zero and the subtotal': '销售记录的优惠金额不能超过商品小计',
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
  const link = document.createElement('a');
  link.href = URL.createObjectURL(blob);
  link.download = template + '-' + paper + '.' + format;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 30000);
}

switchGroup('#templates', value => { template = value; editor(); });
switchGroup('#widths', value => { paper = value; refresh(); });
switchGroup('#views', value => { view = value; $('#canvas').scrollTo(0, 0); display(); });
$('#restore').onclick = () => { drafts[template] = structuredClone(examples[template]); editor(); };
$('#out').onclick = () => resize(-10);
$('#in').onclick = () => resize(10);
$('#scale').onclick = () => resize(100 - zoom);
$('#svg-download').onclick = () => download('svg');
$('#bin-download').onclick = () => download('bin');
editor();
