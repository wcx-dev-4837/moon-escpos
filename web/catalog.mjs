const key = 'moon-escpos.products.v1';
export { key as productKey };
const maxInt = 2147483647;

// Never multiply floating-point yuan amounts by 100.
export function cents(value) {
  if (!/^\d+(\.\d{0,2})?$/.test(value)) return null;
  const [whole, part = ''] = value.split('.');
  const amount = Number(whole + part.padEnd(2, '0'));
  return amount <= maxInt ? amount : null;
}

function validText(value, max) {
  return typeof value === 'string' && value.length > 0 && value.length <= max &&
    value === value.trim() && !/[\x00-\x1f\x7f]/.test(value);
}

function validNumber(value) {
  return Number.isInteger(value) && value >= 0 && value <= maxInt;
}

export function isManualSku(sku) {
  return /^~manual-[a-z0-9]{16}$/i.test(sku);
}

function validate(product) {
  if (!validText(product.sku, 64)) throw new Error('请填写商品编号，最多 64 个字符');
  if (!validText(product.name, 100)) throw new Error('请填写商品名称，最多 100 个字符');
  if (!validText(product.color, 49) || !validText(product.size, 49)) {
    throw new Error('请填写颜色和尺码，每项最多 49 个字符');
  }
  if (!validNumber(product.unit_price_cents)) throw new Error('售价需在 0 至 21474836.47 元之间，最多两位小数');
  if (product.stock !== null && !validNumber(product.stock)) throw new Error('库存需为 0 至 2147483647 的整数');
  if (product.barcode !== '' && !validText(product.barcode, 100)) throw new Error('条码格式无效');
}

export function validProducts(products) {
  if (!Array.isArray(products)) return false;
  try {
    const skus = new Set();
    const codes = new Set();
    for (const p of products) {
      validate(p);
      const sku = p.sku.toLowerCase();
      if (skus.has(sku) || (p.barcode && codes.has(p.barcode))) return false;
      skus.add(sku);
      if (p.barcode) codes.add(p.barcode);
    }
    return true;
  } catch {
    return false;
  }
}

export function listProducts(storage, query = '') {
  const raw = storage.getItem(key);
  let products;
  try {
    products = JSON.parse(raw ?? '[]');
    if (!validProducts(products)) throw new Error();
  } catch {
    throw new Error('商品库数据异常，已停止写入以保留原始数据');
  }
  const terms = query.trim().toLowerCase().split(/\s+/);
  if (!terms[0]) return products;
  return products.filter(p => {
    const search = [p.sku, p.name, p.color, p.size, p.barcode].join(' ').toLowerCase();
    return terms.every(term => search.includes(term));
  });
}

function currentIndex(products, original) {
  const index = products.findIndex(p => p.sku === original.sku);
  if (index < 0 || JSON.stringify(products[index]) !== JSON.stringify(original)) {
    throw new Error('商品已被修改或删除，请重新打开商品库');
  }
  return index;
}

export function saveProduct(storage, form, original = null) {
  const stock = form.stock.trim();
  const product = {
    sku: form.sku.trim(), name: form.name.trim(), color: form.color.trim(), size: form.size.trim(),
    barcode: form.barcode.trim(), unit_price_cents: cents(form.price.trim()),
    stock: stock === '' ? null : /^\d+$/.test(stock) ? Number(stock) : NaN,
  };
  validate(product);
  // Older catalogs with a conflicting SKU must still be readable and editable.
  if (isManualSku(product.sku)) throw new Error('此编号保留给手工录入的商品，请更换商品编号');
  const products = listProducts(storage);
  const index = original ? currentIndex(products, original) : -1;
  for (const [i, p] of products.entries()) {
    if (i === index) continue;
    if (p.sku.toLowerCase() === product.sku.toLowerCase()) throw new Error('商品编号已存在，请为不同规格使用独立编号');
    if (product.barcode && p.barcode === product.barcode) throw new Error('条码已被「' + p.name + '」使用');
  }
  if (original) products.splice(index, 1);
  products.unshift(product);
  storage.setItem(key, JSON.stringify(products));
  return product;
}

export function deleteProduct(storage, original) {
  const products = listProducts(storage);
  products.splice(currentIndex(products, original), 1);
  storage.setItem(key, JSON.stringify(products));
}

const demoProducts = [
  { sku: 'JK-XL-NVY', name: '水洗牛仔外套', color: '深蓝', size: 'XL', price: '259.00', stock: '18', barcode: '6901234500011' },
  { sku: 'HD-XL-BLK', name: '重磅加绒连帽卫衣', color: '黑色', size: 'XL', price: '299.00', stock: '24', barcode: '6901234500028' },
  { sku: 'HD-L-BLU', name: '重磅加绒连帽卫衣', color: '雾霾蓝', size: 'L', price: '299.00', stock: '15', barcode: '6901234500035' },
  { sku: 'JN-L-BLU', name: '直筒牛仔长裤', color: '复古蓝', size: 'L', price: '239.00', stock: '20', barcode: '6901234500042' },
  { sku: 'TS-M-WHT', name: '纯棉基础短袖T恤', color: '白色', size: 'M', price: '69.00', stock: '45', barcode: '6901234500059' },
  { sku: 'TS-L-BLK', name: '纯棉基础短袖T恤', color: '黑色', size: 'L', price: '69.00', stock: '36', barcode: '0069012345006' },
];

export function seedDemoProducts(storage) {
  if (listProducts(storage).length) throw new Error('商品库已有商品，未覆盖现有数据');
  for (const item of [...demoProducts].reverse()) {
    saveProduct(storage, item);
  }
  return listProducts(storage);
}

// Keyboard-wedge scanners submit an entire string. Never guess from a partial match.
export function scanProduct(storage, value) {
  const code = value.trim();
  if (!code) throw new Error('请扫描商品条码或输入编号');
  const sku = code.toLowerCase();
  const matches = listProducts(storage).filter(p => p.barcode === code || p.sku.toLowerCase() === sku);
  if (!matches.length) throw new Error('未找到该条码或编号，请核对商品库');
  if (matches.length > 1) throw new Error('条码和编号对应不同商品，请使用「从库选品」');
  return matches[0];
}

// Copy only receipt fields. A later price change must not reprice existing lines.
export function addProduct(items, product) {
  const { sku, name, unit_price_cents } = product;
  const spec = product.color + '/' + product.size;
  const existing = items.find(item => item.sku === sku && item.name === name &&
    item.spec === spec && item.unit_price_cents === unit_price_cents);
  if (existing) {
    if (!existing.qty || existing.qty >= maxInt) throw new Error('请先检查订单中该商品的数量');
    existing.qty++;
    return existing;
  }
  const item = { sku, name, spec, qty: 1, unit_price_cents };
  items.push(item);
  return item;
}
