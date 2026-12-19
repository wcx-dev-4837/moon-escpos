import { listOrders, sameOrder } from './history.mjs';
import { shifts, movement, settle, money, csv } from './reconcile.mjs';

const field = name => document.getElementById('settle-' + name);

function text(tag, value) {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
}

export function setupReconcile(downloadFile, openReport) {
  const dialog = field('dialog');
  const day = field('day');
  const shift = field('shift');
  const rows = field('rows');
  const create = field('create');
  const download = field('export');
  const toggle = field('toggle');
  let history, groups, checks, summary;

  function error(message) {
    field('error').hidden = !message;
    field('error').textContent = message;
    if (message) {
      summary = null;
      field('summary').hidden = true;
      create.disabled = download.disabled = true;
    }
  }

  function update() {
    const selected = groups[shift.value].records.filter((_, i) => checks[i].checked);
    field('count').textContent = '已选 ' + selected.length + ' / ' + checks.length + ' 笔';
    toggle.textContent = selected.length === checks.length ? '取消全选' : '全选';
    try {
      summary = settle(selected);
      error('');
      field('net').textContent = '¥' + money(summary.net);
      const channels = field('channels');
      channels.replaceChildren();
      for (const [method, net] of summary.channels) {
        channels.append(text('span', method + ' ¥' + money(net)));
      }
      field('summary').hidden = false;
      create.disabled = download.disabled = false;
    } catch (e) {
      error(e.message);
    }
  }

  function showRows() {
    rows.replaceChildren();
    checks = [];
    for (const record of groups[shift.value].records) {
      const row = movement(record);
      const label = document.createElement('label');
      const check = document.createElement('input');
      check.type = 'checkbox';
      check.checked = true;
      check.onchange = update;
      checks.push(check);
      const info = document.createElement('span');
      info.append(text('strong', (row.sale ? '销售' : '退换货') + ' · ' + row.number),
        text('small', row.time.slice(11) + ' · ' + row.method + ' · ' + record.paper));
      label.append(check, info, text('b', '¥' + money(row.net)));
      rows.append(label);
    }
    rows.scrollTop = 0;
    update();
  }

  function showShifts() {
    shift.replaceChildren();
    groups.forEach((group, i) => {
      if (group.day === day.value) shift.add(new Option(group.store + ' · ' + group.cashier, i));
    });
    showRows();
  }

  field('open').onclick = () => {
    field('body').hidden = true;
    try {
      history = listOrders(localStorage);
      groups = shifts(history);
      if (!groups.length) {
        error('暂无销售或退换货记录，请先保存订单。');
      } else {
        day.replaceChildren();
        for (const date of new Set(groups.map(group => group.day))) day.add(new Option(date, date));
        showShifts();
        field('body').hidden = false;
      }
    } catch {
      error('无法读取历史订单，请检查本机数据或恢复备份。');
    }
    dialog.showModal();
  };
  day.onchange = showShifts;
  shift.onchange = showRows;
  toggle.onclick = () => {
    const all = checks.every(check => check.checked);
    for (const check of checks) check.checked = !all;
    update();
  };

  function current() {
    if (!summary) return false;
    try {
      if (sameOrder(history, listOrders(localStorage))) return true;
    } catch {
      error('无法重新读取历史订单，请检查本机数据。');
      return false;
    }
    error('历史订单已变化，请重新打开日结对账。');
    return false;
  }

  create.onclick = () => {
    if (current() && openReport(summary.order)) dialog.close();
  };
  download.onclick = () => {
    if (!current()) return;
    const blob = new Blob([csv(summary)], { type: 'text/csv;charset=utf-8' });
    downloadFile(blob, 'moon-escpos-' + day.value + '.csv');
  };
}
