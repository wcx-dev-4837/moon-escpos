import { exclusive } from './storage.mjs';
import { listProducts, saveProduct, deleteProduct, seedDemoProducts } from './catalog.mjs';

const dialog = document.querySelector('#catalog-dialog');
const $ = selector => dialog.querySelector(selector);
const list = $('#catalog-list');
const form = $('#product-form');
const search = $('#catalog-search');
const products = $('#products');
const error = $('#catalog-error');
let editing = null;
let pick = null;

function report(e) {
  error.textContent = e instanceof DOMException
    ? '无法访问商品库，请检查浏览器的存储权限和剩余空间。' : e.message;
  error.hidden = false;
}

function edit(product) {
  editing = product;
  list.hidden = true;
  form.hidden = false;
  error.hidden = true;
  $('#catalog-title').textContent = product ? '编辑商品' : '新增商品';
  form.reset();
  if (product) {
    const fields = { ...product, price: (product.unit_price_cents / 100).toFixed(2) };
    for (const control of form.querySelectorAll('input')) control.value = fields[control.name] ?? '';
  }
  form.elements.namedItem('sku').focus();
}

function text(tag, value) {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
}

function action(label, style, fn) {
  const button = text('button', label);
  button.className = style;
  button.onclick = async () => {
    try {
      await fn();
    } catch (e) {
      report(e);
    }
  };
  return button;
}

function productRow(product) {
  const row = document.createElement('article');
  const info = document.createElement('div');
  info.className = 'product-info';
  info.append(text('strong', product.name), text('span', product.color + ' / ' + product.size),
    text('small', product.sku + (product.barcode ? ' · ' + product.barcode : '')));
  const price = document.createElement('div');
  price.className = 'product-price';
  price.append(text('strong', '¥' + (product.unit_price_cents / 100).toFixed(2)),
    text('small', product.stock === null ? '库存未登记' : '库存 ' + product.stock));
  const actions = document.createElement('div');
  actions.className = 'product-actions';
  actions.append(action('编辑', 'quiet', () => edit(product)),
    action('删除商品', 'quiet bin', async () => {
      if (!confirm('从商品库删除「' + product.name + ' · ' + product.sku + '」？已开订单会保留。')) return;
      await exclusive(() => deleteProduct(localStorage, product));
      display();
    }));
  if (pick) actions.append(action('加入', 'pick', () => {
    pick(product);
    dialog.close();
  }));
  row.append(info, price, actions);
  return row;
}

function display() {
  error.hidden = true;
  products.replaceChildren();
  $('#product-count').textContent = '';
  try {
    const result = listProducts(localStorage, search.value);
    $('#product-count').textContent = '共 ' + result.length + ' 款';
    if (!result.length) {
      const searching = Boolean(search.value.trim());
      const empty = document.createElement('div');
      empty.className = 'empty';
      empty.append(text('p', searching
        ? '没有匹配的商品，请换个关键词。'
        : '还没有商品，点击「新增商品」录入，或载入示例商品体验选品开单。'));
      if (!searching) {
        empty.append(action('载入示例商品', 'seed', async () => {
          await exclusive(() => seedDemoProducts(localStorage));
          display();
          search.focus();
        }));
      }
      products.append(empty);
    }
    for (const product of result) products.append(productRow(product));
  } catch (e) {
    report(e);
  }
}

function showList() {
  editing = null;
  form.hidden = true;
  list.hidden = false;
  $('#catalog-title').textContent = '商品库';
  display();
  search.focus();
}

export function openCatalog(target = '', onPick = null) {
  pick = onPick;
  $('#pick-target').textContent = target ? '加入到「' + target + '」' : '';
  search.value = '';
  dialog.showModal();
  showList();
}

$('#product-new').onclick = () => edit(null);
$('#product-cancel').onclick = showList;
search.oninput = display;
form.onsubmit = async event => {
  event.preventDefault();
  try {
    const original = editing;
    const data = Object.fromEntries(new FormData(form));
    await exclusive(() => saveProduct(localStorage, data, original));
    search.value = '';
    showList();
    products.scrollTop = 0;
  } catch (e) {
    report(e);
  }
};
dialog.addEventListener('close', () => { pick = null; editing = null; });
window.addEventListener('storage', () => {
  if (dialog.open && !list.hidden) display();
});
