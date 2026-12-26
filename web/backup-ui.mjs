import { money } from './reconcile.mjs';
import { captureInterruption, captureLedger, reviewCapturedLedger, reviewBackupRefunds, exportBackup, previewRestore } from './backup.mjs';
import { members, transactions } from './store.mjs';
import { exclusive, pendingKey } from './storage.mjs';
import { listProducts } from './catalog.mjs';
import { listOrders, orderLimit } from './history.mjs';

const labels = { products: '商品库', orders: '历史订单', members: '会员', transactions: '成交流水' };
const field = name => document.getElementById('backup-' + name);

function count(list, unit) {
  try {
    return list(localStorage).length + unit;
  } catch {
    return '无法读取';
  }
}

function describe(plan) {
  const tbody = field('preview').querySelector('tbody');
  tbody.replaceChildren();
  const skipped = [];
  for (const [key, label] of Object.entries(labels)) {
    const data = plan[key];
    if (!data) continue;
    const row = tbody.insertRow();
    for (const value of [label, data.before ?? '异常', data.incoming, data.after]) {
      row.insertCell().textContent = value;
    }
    if (data.skipped) skipped.push(label + '跳过 ' + data.skipped + ' 条重复或冲突记录。');
    if (data.full) skipped.push('历史订单上限为 ' + orderLimit + ' 条，另跳过 ' + data.full + ' 条。');
  }
  const replace = plan.mode === 'replace';
  const summary = field('summary');
  summary.classList.toggle('warning', replace && plan.changed);
  summary.textContent = plan.recovery
    ? '检测到未完成的写入。请先停止其他页面的操作并核对备份。替换将覆盖全部本机数据并解除入账限制。'
    : !plan.changed ? '本机数据无需更改。' : replace
    ? '将覆盖上表中的本机数据，空列表会清空对应项目。建议先下载备份。'
    : '只添加新记录，保留本机已有数据。';
  summary.textContent += skipped.join('');
  field('apply').classList.toggle('danger', replace);
  field('apply').disabled = !plan.changed;
  field('preview').hidden = false;
}

// Wait for the end of the writer's storage events, even after acquiring
// its lock. On timeout, exportBackup still refuses an unfinished snapshot.
async function waitForWrites() {
  if (localStorage.getItem(pendingKey) === null) return;
  await new Promise(resolve => {
    const timeout = setTimeout(finish, 3000);
    function finish() {
      clearTimeout(timeout);
      window.removeEventListener('storage', changed);
      resolve();
    }
    function changed(event) {
      if (event.key === pendingKey && event.newValue === null) finish();
    }
    window.addEventListener('storage', changed);
  });
}

function describeInterruption(data, name) {
  const result = field('incident-result');
  function line(text, warning = false) {
    const p = document.createElement('p');
    p.textContent = text;
    if (warning) p.className = 'warning';
    result.append(p);
  }
  const quantity = n => n === null ? '未登记' : n;
  const kinds = { localOnly: '仅本机有', referenceOnly: '仅备份有', changed: '内容不同' };
  if (data.referenceAt !== null) {
    line('对照文件 ' + name + ' · ' + new Date(data.referenceAt).toLocaleString('zh-CN'));
  }
  for (const [key, label] of Object.entries(labels)) {
    const item = data.collections[key];
    if (item.state !== 'valid') {
      line(label + (item.state === 'missing' ? ' · 本机未保存' : ' · 未通过校验，已保留原文'), true);
      continue;
    }
    const diff = item.differences;
    line(label + ' · 本机 ' + item.count + ' 条' + (diff ? '，差异 ' + diff.length + ' 条' : ''));
    if (!diff) continue;
    for (const row of diff.slice(0, 10)) {
      line(row.key + ' · ' + ('localStock' in row
        ? '库存，备份 ' + quantity(row.referenceStock) + '，本机 ' + quantity(row.localStock)
        : kinds[row.kind]));
    }
    if (diff.length > 10) line('其余 ' + (diff.length - 10) + ' 条见现场副本');
  }
}

export function setupBackup(notify, downloadFile) {
  const dialog = field('dialog');
  const input = field('file');
  let raw, plan, review, incident;
  let revision = 0;
  let exportRevision = 0;

  function clearReview() {
    revision++;
    review = null;
    field('audit-result').replaceChildren();
    field('audit-download').hidden = true;
    field('audit-local').disabled = false;
    incident = null;
    field('incident-result').replaceChildren();
    field('incident-download').hidden = true;
    field('incident-local').disabled = field('incident-compare').disabled = false;
  }

  function showReview(data, source) {
    const result = field('audit-result');
    function line(text, warning = false) {
      const p = document.createElement('p');
      if (warning) p.className = 'warning';
      p.textContent = text;
      result.append(p);
    }
    line(source + ' · 超额 ' + data.excess.length + ' 项，未匹配原单 ' + data.unmatched.length + ' 笔');
    const yuan = cents => '¥' + money(BigInt(cents));
    for (const row of data.excess) {
      line(row.store + ' · 原单 ' + row.original_no + ' · ' + row.sku +
        ' · 退货单 ' + row.refund_nos.join('、') + ' · 已退 ' + yuan(row.refunded_cents) +
        '，可退 ' + yuan(row.limit_cents) + '，超额 ' + yuan(row.excess_cents), true);
    }
    for (const row of data.unmatched) {
      line(row.store + ' · 退货单 ' + row.refund_no + ' · 未找到原单 ' + row.original_no + '，请人工核对', true);
    }
    review = data;
    field('audit-download').hidden = false;
    field('audit-download').scrollIntoView({ block: 'nearest' });
  }

  // A preview authorizes a particular restore only while it is visible.
  function beginReview() {
    clearReview();
    error();
    plan = null;
    field('preview').hidden = true;
    field('apply').disabled = true;
    for (const button of field('mode').children) button.setAttribute('aria-pressed', 'false');
  }

  function refreshStatus() {
    field('count').hidden = true;
    try {
      const pending = localStorage.getItem(pendingKey) !== null;
      field('interruption').hidden = !pending;
      // Normal list readers treat an absent key as empty. That is not a
      // reliable count when an interrupted write may have lost the list.
      if (pending) return;
      field('count').textContent = ['商品 ' + count(listProducts, ' 款'), '历史 ' + count(listOrders, ' 条'),
        '会员 ' + count(members, ' 位'), '成交 ' + count(transactions, ' 笔')].join('　');
      field('count').hidden = false;
    } catch {
      field('interruption').hidden = true;
      error('无法访问本机数据，请检查浏览器存储权限');
    }
  }
  window.addEventListener('storage', event => {
    if (!dialog.open || (event.key !== null && !event.key.startsWith('moon-escpos.'))) return;
    if (event.key === pendingKey || event.key === null) refreshStatus();
    if (incident || field('incident-local').disabled) {
      clearReview();
      error('本机数据已变化，请重新核对');
    }
  });

  async function inspect(compare) {
    beginReview();
    const request = revision;
    const reference = compare ? raw : null;
    field('incident-local').disabled = field('incident-compare').disabled = true;
    try {
      if (compare && !reference) throw new Error('请先选择完整备份');
      const captured = await exclusive(() => captureInterruption(localStorage, reference));
      if (request !== revision || !dialog.open) return;
      describeInterruption(captured, input.files[0]?.name);
      incident = captured;
      field('incident-download').hidden = false;
      field('incident-download').scrollIntoView({ block: 'nearest' });
    } catch (e) {
      if (request !== revision || !dialog.open) return;
      const warning = document.createElement('p');
      warning.className = 'warning';
      warning.textContent = e.message;
      field('incident-result').replaceChildren(warning);
    } finally {
      if (request === revision) field('incident-local').disabled = field('incident-compare').disabled = false;
    }
  }
  field('incident-local').onclick = () => inspect(false);
  field('incident-compare').onclick = () => inspect(true);
  field('incident-download').onclick = () => {
    if (!incident) return;
    const data = new Blob([JSON.stringify(incident, null, 2)], { type: 'application/json' });
    downloadFile(data, 'moon-escpos-interruption-' + incident.exportedAt + '.json');
  };

  field('audit-local').onclick = async () => {
    beginReview();
    const request = revision;
    field('audit-local').disabled = true;
    try {
      const captured = await exclusive(async () => {
        await waitForWrites();
        return captureLedger(localStorage);
      });
      if (request === revision && dialog.open) showReview(reviewCapturedLedger(captured), '本机流水');
    } catch (e) {
      if (request === revision) error(e.message);
    } finally {
      if (request === revision) field('audit-local').disabled = false;
    }
  };
  field('audit-file').onclick = () => {
    beginReview();
    if (!raw) return;
    try {
      showReview(reviewBackupRefunds(raw), input.files[0].name);
    } catch (e) {
      error(e.message);
    }
  };
  field('audit-download').onclick = () => {
    if (!review) return;
    const data = new Blob([JSON.stringify(review, null, 2)], { type: 'application/json' });
    downloadFile(data, 'moon-escpos-refund-audit-' + review.source + '-' + review.exportedAt + '.json');
  };

  function error(message = '') {
    field('error').textContent = message;
    field('error').hidden = !message;
  }

  // An export may still be queued for a Web Lock when the dialog reopens.
  function cancelExport() {
    exportRevision++;
    field('download').disabled = false;
  }

  function reset() {
    cancelExport();
    clearReview();
    field('incident-compare').hidden = true;
    field('audit-file').hidden = true;
    raw = plan = null;
    error();
    field('mode').hidden = field('preview').hidden = true;
    field('name').textContent = '选择本应用导出的 JSON 备份，预览后再确认恢复。';
  }

  function preview(mode) {
    clearReview();
    error();
    plan = null;
    field('preview').hidden = true;
    for (const button of field('mode').children) {
      button.setAttribute('aria-pressed', button.dataset.mode === mode);
    }
    try {
      plan = previewRestore(localStorage, raw, mode);
      field('name').textContent = input.files[0].name + ' · ' + new Date(plan.exportedAt).toLocaleString('zh-CN');
      describe(plan);
    } catch (e) {
      error('无法恢复。' + e.message);
    }
  }

  field('open').onclick = () => {
    reset();
    refreshStatus();
    field('scope').value = 'all';
    dialog.showModal();
  };
  dialog.onclose = () => {
    input.value = '';
    reset();
  };
  field('scope').onchange = cancelExport;
  field('download').onclick = async () => {
    const request = ++exportRevision;
    const current = () => request === exportRevision && dialog.open;
    const scope = field('scope').value;
    field('download').disabled = true;
    try {
      error();
      const data = await exclusive(async () => {
        if (!current()) return;
        if (scope === 'all') await waitForWrites();
        if (current()) return exportBackup(localStorage, scope);
      });
      if (!current() || !data) return;
      const stamp = new Date().toISOString().replace(/[:.]/g, '-');
      downloadFile(new Blob([data], { type: 'application/json' }), 'moon-escpos-' + scope + '-' + stamp + '.json');
    } catch (e) {
      if (current()) error(e.message);
    } finally {
      if (current()) field('download').disabled = false;
    }
  };

  field('select').onclick = () => {
    input.value = '';
    reset();
    input.click();
  };
  input.onchange = async () => {
    reset();
    const [file] = input.files;
    if (!file) return;
    field('name').textContent = '正在读取备份…';
    try {
      const text = await file.text();
      if (!dialog.open || input.files[0] !== file) return;
      raw = text;
      field('incident-compare').hidden = false;
      field('audit-file').hidden = false;
      field('name').textContent = file.name;
      field('mode').hidden = false;
      preview('merge');
    } catch {
      if (input.files[0] === file) error('无法读取文件，请重新选择。');
    }
  };
  for (const button of field('mode').children) {
    button.onclick = () => preview(button.dataset.mode);
  }
  field('apply').onclick = async () => {
    if (!plan?.changed) return;
    const targets = Object.keys(labels).filter(k => plan[k]).map(k => labels[k]).join('、');
    if (plan.mode === 'replace' && !confirm('确认用备份替换本机的' + targets + '？此操作无法撤销。')) return;
    try {
      const confirmed = plan;
      field('apply').disabled = true;
      const applied = await exclusive(() => {
        if (!dialog.open || plan !== confirmed) return false;
        confirmed.apply();
        return true;
      });
      if (!applied) return;
      dialog.close();
      notify('已恢复' + targets + '，当前草稿保持不变');
    } catch (e) {
      error(e.message);
      field('apply').disabled = true;
    }
  };
}
