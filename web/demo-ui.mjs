import { createDemo } from './demo.mjs';
import { render } from './bridge.mjs';
import { money } from './reconcile.mjs';

const $ = id => document.getElementById(id);
const yuan = amount => '¥' + money(amount);
const initial = { step: 'sale', discount: '2000', exchange: 'yes', paper: '58mm', views: 'svg' };
let state, demo;

function showError(error) {
  $('error').hidden = false;
  $('error').textContent = error.message;
  $('next').disabled = true;
}

function update(change) {
  try {
    const next = { ...state, ...change };
    if (!demo || next.discount !== state.discount || next.exchange !== state.exchange) {
      demo = createDemo(Number(next.discount), next.exchange === 'yes');
    }
    state = next;
    $('error').hidden = true;
    for (const button of document.querySelectorAll('[data-value]')) {
      button.setAttribute('aria-pressed', String(state[button.parentNode.id] === button.dataset.value));
    }
    if ('step' in change || 'discount' in change || 'exchange' in change) showStep();
    showReceipt();
  } catch (e) {
    showError(e);
  }
}

function detail(title, description, amount) {
  const row = document.createElement('div');
  const name = document.createElement('span');
  const info = document.createElement('small');
  const value = document.createElement('strong');
  name.textContent = title;
  info.textContent = description;
  value.textContent = amount;
  row.append(name, info, value);
  $('details').append(row);
}

function showStep() {
  for (const button of $('steps').children) {
    if (button.dataset.step === state.step) button.setAttribute('aria-current', 'step');
    else button.removeAttribute('aria-current');
  }
  const { sale, refund, shift } = demo;
  const selling = state.step === 'sale';
  const final = state.step === 'shift';
  $('discount').hidden = !selling;
  $('exchange').hidden = state.step !== 'refund';
  $('result').hidden = true;
  $('next').disabled = false;
  $('details').replaceChildren();
  const row = demo[state.step];
  $('source').textContent = row.order.store_name + '  /  ' +
    (final ? shift.rows[0].time.slice(0, 10) : row.number);
  $('caption').textContent = selling ? '销售实收' : final ? '本班净收' : '应退金额';
  $('total').textContent = yuan(row.net < 0n ? -row.net : row.net);
  if (final) {
    $('guide').textContent = '用两笔成交流水生成日结单，再把完整备份恢复到空白店铺，核对金额和库存。';
    detail('销售收款', sale.time.slice(11, 16) + ' · ' + sale.method, yuan(sale.net));
    detail('退换支出', refund.time.slice(11, 16) + ' · ' + refund.method, '−' + yuan(-refund.net));
    detail('渠道合计', sale.method, yuan(shift.channels.get(sale.method)));
    $('next').textContent = '验证备份恢复';
    return;
  }
  $('guide').textContent = selling ? '顾客买了一件白色 T 恤和一件卫衣。切换优惠，看看本次实收和后续退款如何变化。'
    : '退回白色 T 恤，按原单实付 ' + yuan(refund.returned) + ' 退款。换货时再扣除新商品的价格。';
  const items = selling ? sale.order.items : [...refund.order.returned_items, ...refund.order.exchange_items];
  for (const item of items) {
    const { before, after } = row.changes.find(c => c.sku === item.sku);
    const label = selling ? '' : after > before ? '退回 · ' : '换入 · ';
    detail(label + item.name, item.spec + ' · 库存 ' + before + ' → ' + after, yuan(BigInt(item.unit_price_cents)));
  }
  if (selling) detail('整单优惠', '原价合计 ' + yuan(sale.gross), '−' + yuan(sale.discount));
  else detail('原单实收', sale.number, yuan(sale.net));
  $('next').textContent = selling ? '查看退换' : '核对日结';
}

function showReceipt() {
  const row = demo[state.step];
  const data = JSON.parse(render(row.template, state.paper, JSON.stringify(row.order)));
  if (data.error) throw new Error(data.error);
  const image = state.views === 'svg';
  $('zoom').hidden = !image;
  $('code').hidden = image;
  if (image) {
    $('receipt').src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(data.svg);
    $('receipt').alt = $('caption').textContent + ' ' + $('total').textContent + ' 的小票预览';
  } else {
    $('code').textContent = data[state.views];
    $('code').scrollTop = 0;
  }
  $('stats').textContent = data.hex.split(' ').length + ' 字节 · ' +
    data.disasm.trimEnd().split('\n').length + ' 条指令与文本';
}

for (const button of document.querySelectorAll('[data-value]')) {
  button.onclick = () => update({ [button.parentNode.id]: button.dataset.value });
}
for (const button of $('steps').children) button.onclick = () => update({ step: button.dataset.step });
$('next').onclick = () => {
  if (state.step !== 'shift') {
    update({ step: state.step === 'sale' ? 'refund' : 'shift' });
    document.querySelector('h1').focus();
    return;
  }
  try {
    const result = demo.verify();
    $('result').textContent = '恢复成功 · ' + result.count + ' 笔流水，净收 ' + yuan(result.net) + '，库存与原记录一致。';
    $('result').hidden = false;
    $('next').textContent = '已核对';
    $('next').disabled = true;
  } catch (e) {
    showError(e);
  }
};
function reset() {
  demo = null;
  update(initial);
}
$('zoom').onclick = () => {
  $('large').src = $('receipt').src;
  $('large').alt = $('receipt').alt;
  $('preview').showModal();
  $('preview').scrollTop = 0;
};
$('licenses-open').onclick = () => $('licenses').showModal();
$('reset').onclick = reset;
reset();
