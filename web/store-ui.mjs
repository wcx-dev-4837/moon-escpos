import { members, saveMember, deleteMember, returnChoices, previewCheckout, transactions, report, reportCsv } from './store.mjs';
import { money } from './reconcile.mjs';
import { exclusive } from './storage.mjs';
import { bindEditForm } from './edit-form.mjs';

const $ = id => document.getElementById(id);
const yuan = amount => '¥' + money(amount);

function node(tag, value, cls = '') {
  const el = document.createElement(tag);
  el.textContent = value;
  el.className = cls;
  return el;
}

function error(area, cause) {
  const el = $(area + '-error');
  el.hidden = !cause;
  el.textContent = cause instanceof DOMException ? '无法访问本机数据，请检查存储权限或剩余空间' : cause?.message ?? '';
}

function pair(label, value) {
  const row = node('div', '', 'store-pair');
  row.append(node('span', label), node('strong', value));
  return row;
}

export function openReturnPicker(order, apply) {
  const dialog = $('return-picker');
  const form = $('return-form');
  const list = $('return-lines');
  const button = $('return-apply');
  const total = $('return-total');
  $('return-source').textContent = order.store_name.trim() + ' · 原单 ' + order.original_order_no.trim();
  $('return-cancel').onclick = () => dialog.close();
  button.disabled = true;
  total.textContent = yuan(0n);
  list.replaceChildren();
  form.oninput = form.onsubmit = null;
  error('return');
  try {
    const plan = returnChoices(localStorage, order);
    const inputs = plan.lines.map(line => {
      const row = node('div', '', 'return-line');
      const detail = node('div', '');
      for (const { item, number } of line.rows) {
        detail.append(node('strong', number + '. ' + item.name + ' · ' + item.spec),
          node('small', '原单价 ' + yuan(BigInt(item.unit_price_cents)) + ' × ' + item.qty));
      }
      detail.append(node('small', line.sku), node('div',
        '原售 ' + line.sold + ' · 已退 ' + line.returned + ' · 可退 ' + line.remaining));
      const label = node('label', '本次退回');
      const input = node('input', '');
      input.inputMode = 'numeric';
      input.placeholder = '0';
      input.autocomplete = 'off';
      input.disabled = line.remaining === 0n;
      input.setAttribute('aria-label', '本次退回 · 第 ' + line.rows[0].number + ' 行 · ' + line.rows[0].item.name);
      label.append(input);
      row.append(detail, label);
      list.append(row);
      return input;
    });
    if (inputs.every(input => input.disabled)) throw new Error('原单商品已全部退回');
    function preview() {
      button.disabled = true;
      total.textContent = yuan(0n);
      error('return');
      try {
        const quantities = inputs.map(input => /^\d*$/.test(input.value.trim()) ? Number(input.value) : NaN);
        if (quantities.every(q => q === 0)) return;
        const quote = plan.quote(quantities);
        total.textContent = yuan(quote.total);
        button.disabled = false;
        return quote.items;
      } catch (e) {
        total.textContent = '—';
        error('return', e);
      }
    }
    form.oninput = preview;
    form.onsubmit = event => {
      event.preventDefault();
      const items = preview();
      if (!items) return;
      dialog.close();
      apply(items);
    };
  } catch (e) {
    error('return', e);
  }
  dialog.onclose = () => {
    if (dialog.open) return;
    form.oninput = form.onsubmit = null;
    list.replaceChildren();
  };
  dialog.showModal();
  list.querySelector('input:enabled')?.focus();
}

function setupCheckout(snapshot, notify) {
  const dialog = $('checkout-dialog');
  const select = $('checkout-member');
  const submit = $('checkout-apply');
  let plan;
  dialog.querySelector('.close-cancel').onclick = () => dialog.close();
  $('checkout-open').onclick = () => {
    error('checkout');
    const record = snapshot();
    const { order } = record;
    $('checkout-order').textContent = [order.store_name, order.order_no, order.payment_method].join(' · ');
    $('checkout-body').hidden = submit.disabled = true;
    plan = null;
    try {
      plan = previewCheckout(localStorage, record);
      $('checkout-label').textContent = record.template === 'sale' ? '销售实收' : plan.net < 0n ? '应退金额' : '应补金额';
      $('checkout-net').textContent = yuan(plan.net < 0n ? -plan.net : plan.net);
      select.replaceChildren(new Option('散客', ''));
      for (const m of plan.customers) select.add(new Option(m.name + ' · ' + m.code, m.id));
      select.disabled = !!plan.original;
      if (plan.original?.memberId) {
        select.value = plan.original.memberId;
        if (!select.value) select.replaceChildren(new Option('原单会员已删除', ''));
      }
      const list = $('checkout-stock');
      list.replaceChildren();
      for (const c of plan.changes) list.append(pair(c.sku, c.before + ' → ' + c.after));
      if (!plan.changes.length) list.append(node('small', '无库存变化'));
      const notes = [];
      if (plan.skipped.length) notes.push('未建档或未登记库存，跳过 ' + plan.skipped.join('、') + '。');
      if (record.template === 'return') {
        notes.push(plan.original ? '已关联原单 ' + order.original_order_no + '，已校验退回数量和折后退款上限。'
          : '未找到原销售流水，无法校验可退数量和金额。请人工核对原单和退款金额。');
      }
      $('checkout-warning').textContent = notes.join(' ');
      $('checkout-warning').hidden = !notes.length;
      $('checkout-body').hidden = submit.disabled = false;
    } catch (e) {
      error('checkout', e);
    }
    dialog.showModal();
  };
  submit.onclick = async () => {
    const confirmed = plan;
    const id = select.value;
    submit.disabled = true;
    try {
      const saved = await exclusive(() => {
        if (dialog.open && plan === confirmed) return confirmed.apply(id);
      });
      if (!saved) return;
      dialog.close();
      notify('已入账 · ' + (confirmed.changes.length ? '库存已更新' : '无库存变化') + ' · 已保存到历史订单');
    } catch (e) {
      error('checkout', e);
    }
  };
}

function setupMembers(openReport) {
  const dialog = $('member-dialog');
  const form = $('member-form');
  const search = $('member-search');
  const list = $('member-rows');
  const editor = bindEditForm(form, saveMember, () => {
    search.value = '';
    display();
  }, e => error('member', e));
  function edit(member) {
    editor.begin(member);
    $('member-title').textContent = member ? '编辑会员' : '新增会员';
    $('member-list').hidden = true;
    form.hidden = false;
    error('member');
    for (const input of form.querySelectorAll('input')) input.value = member?.[input.name] ?? '';
    $('member-code').focus();
  }
  function action(label, handler) {
    const button = node('button', label, 'quiet');
    button.onclick = handler;
    return button;
  }
  function display() {
    editor.cancel();
    $('member-title').textContent = '会员管理';
    $('member-list').hidden = false;
    form.hidden = true;
    error('member');
    list.replaceChildren();
    $('member-count').textContent = '';
    try {
      const customers = members(localStorage, search.value);
      const totals = new Map();
      for (const r of transactions(localStorage)) {
        if (!r.memberId) continue;
        if (!totals.has(r.memberId)) totals.set(r.memberId, []);
        totals.get(r.memberId).push(r);
      }
      $('member-count').textContent = customers.length ? '共 ' + customers.length + ' 位会员 · 按已确认成交统计'
        : search.value ? '未找到匹配的会员' : '暂无会员，可先创建会员再关联成交。';
      for (const m of customers) {
        const entry = node('article', '');
        const info = pair(m.name, yuan(report(totals.get(m.id) ?? []).net));
        const details = node('small', '会员号 ' + m.code + (m.phone ? ' · ' + m.phone.replace(/.(?=.{4})/g, '*') : ''));
        const actions = node('div', '', 'store-actions');
        actions.append(action('消费明细', () => openReport(m)), action('编辑会员', () => edit(m)),
          action('删除会员', async () => {
            if (!confirm('删除会员「' + m.name + '」的资料？成交流水将保留，重新创建会员不会继承旧消费。')) return;
            try {
              await exclusive(() => deleteMember(localStorage, m));
              display();
            } catch (e) { error('member', e); }
          }));
        entry.append(info, details, actions);
        list.append(entry);
      }
    } catch (e) { error('member', e); }
  }
  $('member-open').onclick = () => {
    search.value = '';
    display();
    dialog.showModal();
    search.focus();
  };
  $('member-new').onclick = () => edit(null);
  $('member-cancel').onclick = display;
  search.oninput = display;
  window.addEventListener('storage', () => { if (dialog.open && form.hidden) display(); });
}

function setupReport(downloadFile) {
  const dialog = $('report-dialog');
  const results = $('report-results');
  const download = $('report-export');
  const from = $('report-from'), to = $('report-to');
  const shop = $('report-store'), cashier = $('report-cashier');
  let ledger, current, member, view;
  function draw() {
    for (const button of $('report-views').children) {
      button.setAttribute('aria-pressed', button.dataset.report === view);
    }
    results.replaceChildren();
    if (!current.rows.length) {
      results.append(node('p', '暂无符合条件的成交。请调整筛选，或在销售单和退换货单中确认成交。'));
    } else if (view === 'rows') {
      for (const row of current.rows) {
        const detail = node('details', '');
        const heading = node('summary', (row.sale ? '销售' : '退换') + ' · ' + row.number + '　' + yuan(row.net));
        detail.append(heading, node('small', [row.time, row.store, row.cashier, row.method].join(' · ')));
        if (row.original) detail.append(pair('原单号', row.original));
        detail.append(pair(row.sale ? '原价 / 优惠' : '退回 / 换入', row.sale
          ? yuan(row.gross) + ' / ' + yuan(row.discount) : yuan(row.returned) + ' / ' + yuan(row.exchanged)));
        for (const c of row.changes) detail.append(pair(c.sku, c.before + ' → ' + c.after));
        results.append(detail);
      }
    } else if (view === 'products') {
      results.append(node('p', '按净件数排序，金额按商品单价计算，未分摊整单优惠。'));
      for (const p of current.products) {
        results.append(pair(p.name + ' · ' + p.sku, p.units + ' 件　' + yuan(p.amount)));
      }
    } else {
      const points = [...current[view]];
      if (view === 'days') points.sort(([a], [b]) => b.localeCompare(a));
      const abs = n => n < 0n ? -n : n;
      const peak = points.reduce((n, [, v]) => abs(v) > n ? abs(v) : n, 1n);
      for (const [key, value] of points) {
        const line = pair(key, yuan(value));
        const bar = node('div', '', 'report-bar');
        const fill = node('div', '', value < 0n ? 'negative' : '');
        fill.style.width = Number(abs(value) * 10000n / peak) / 100 + '%';
        bar.append(fill);
        results.append(line, bar);
      }
    }
  }
  function update() {
    error('report');
    try {
      current = report(ledger, { from: from.value, to: to.value, store: shop.value,
        cashier: cashier.value, memberId: member?.id });
      $('report-net').textContent = yuan(current.net);
      $('report-count').textContent = '销售 ' + current.sales + ' 笔 · 退换 ' + current.returns + ' 笔';
      $('report-metrics').replaceChildren(...[['销售原价', current.gross], ['优惠', current.discount],
        ['退回', current.returned], ['换入', current.exchanged]].map(([label, amount]) => pair(label, yuan(amount))));
      $('report-body').hidden = false;
      download.disabled = !current.rows.length;
      draw();
    } catch (e) {
      $('report-body').hidden = download.disabled = true;
      error('report', e);
    }
  }
  function load() {
    try {
      ledger = transactions(localStorage);
      for (const [control, field, all] of [[shop, 'store_name', '全部门店'], [cashier, 'cashier', '全部收银员']]) {
        const value = control.value;
        control.replaceChildren(new Option(all, ''));
        for (const name of new Set(ledger.map(r => r.order[field].trim()))) control.add(new Option(name, name));
        control.value = value;
        if (control.selectedIndex < 0) control.selectedIndex = 0;
      }
      update();
    } catch (e) {
      ledger = [];
      $('report-body').hidden = download.disabled = true;
      error('report', e);
    }
  }
  function reset() {
    from.value = to.value = shop.value = cashier.value = '';
    load();
  }
  for (const control of [from, to, shop, cashier]) control.onchange = update;
  for (const button of $('report-views').children) button.onclick = () => { view = button.dataset.report; draw(); };
  $('report-reset').onclick = reset;
  download.onclick = () => {
    const blob = new Blob([reportCsv(current)], { type: 'text/csv;charset=utf-8' });
    downloadFile(blob, 'moon-escpos-sales-' + (from.value || 'all') + '-' + (to.value || 'all') + '.csv');
  };
  window.addEventListener('storage', () => { if (dialog.open) load(); });
  return customer => {
    member = customer;
    view = member ? 'rows' : 'days';
    $('report-title').textContent = member ? '会员消费明细' : '销售报表';
    $('report-hint').textContent = member ? member.name + ' · 会员号 ' + member.code
      : '按本机成交日期统计，仅包含已确认入账的销售和退换货。';
    reset();
    dialog.showModal();
  };
}

export function setupStore(snapshot, notify, downloadFile) {
  const openReport = setupReport(downloadFile);
  $('report-open').onclick = () => openReport();
  setupMembers(openReport);
  setupCheckout(snapshot, notify);
}
