///|
/// A rejected operation leaves the caller's records unchanged.
#derive(Debug)
pub(all) suberror StoreError {
  InvalidRecord(String)
}

///|
/// Prices are integer cents. None means inventory is not tracked.
#derive(Eq, Debug, FromJson, ToJson)
pub(all) struct Product {
  sku : String
  name : String
  color : String
  size : String
  barcode : String
  unit_price_cents : Int32
  stock : Int32?
}

///|
/// Use an immutable id for history. Codes and optional phone numbers can change.
#derive(Eq, Debug, FromJson, ToJson)
pub(all) struct Member {
  id : String
  name : String
  code : String
  phone : String
}

///|
fn valid_text(value : String, limit : Int32) -> Bool {
  value.length() > 0 &&
  value.length() <= limit &&
  value.trim().to_owned() == value &&
  !value.iter().any(c => c.is_ascii_control())
}

///|
/// Manual receipt identifiers are reserved. Older catalogs remain readable.
pub fn is_manual_sku(sku : String) -> Bool {
  let folded = sku.to_lower()
  folded.length() == 24 &&
  folded.has_prefix("~manual-") &&
  folded[8:].iter().all(c => c.is_ascii_lowercase() || c.is_ascii_digit())
}

///|
/// Validate the whole catalog before replacing it. Supply a Unicode lowercase
/// function for stores that use case-insensitive non-ASCII product codes.
pub fn validate_catalog(
  products : Array[Product],
  fold~ : (String) -> String = String::to_lower,
) -> Unit raise StoreError {
  let skus : Map[String, Unit] = Map([])
  let codes : Map[String, String] = Map([])
  for p in products {
    guard valid_text(p.sku, 64) else {
      raise InvalidRecord("请填写商品编号，最多 64 个字符")
    }
    guard valid_text(p.name, 100) else {
      raise InvalidRecord("请填写商品名称，最多 100 个字符")
    }
    guard valid_text(p.color, 49) && valid_text(p.size, 49) else {
      raise InvalidRecord(
        "请填写颜色和尺码，每项最多 49 个字符",
      )
    }
    guard p.unit_price_cents >= 0 else {
      raise InvalidRecord("售价不能为负数")
    }
    if p.stock is Some(n) && n < 0 {
      raise InvalidRecord("库存不能为负数")
    }
    let key = fold(p.sku)
    guard !skus.contains(key) else {
      raise InvalidRecord(
        "商品编号已存在，请为不同规格使用独立编号",
      )
    }
    skus[key] = ()
    if p.barcode != "" {
      guard valid_text(p.barcode, 100) else {
        raise InvalidRecord("条码格式无效")
      }
      if codes.get(p.barcode) is Some(name) {
        raise InvalidRecord("条码已被「\{name}」使用")
      }
      codes[p.barcode] = p.name
    }
  }
}

///|
/// Allow unlisted phones and preserve leading zeroes in codes and numbers.
pub fn validate_members(
  members : Array[Member],
  fold~ : (String) -> String = String::to_lower,
) -> Unit raise StoreError {
  let ids : Map[String, Unit] = Map([])
  let codes : Map[String, Unit] = Map([])
  let phones : Map[String, Unit] = Map([])
  for m in members {
    guard valid_text(m.id, 80) && !ids.contains(m.id) && valid_text(m.name, 60) else {
      raise InvalidRecord("会员资料无效，请检查姓名和记录编号")
    }
    let code = fold(m.code)
    guard valid_text(m.code, 40) && !codes.contains(code) else {
      raise InvalidRecord("会员号无效或重复")
    }
    ids[m.id] = ()
    codes[code] = ()
    if m.phone != "" {
      let start = if m.phone.has_prefix("+") { 1 } else { 0 }
      let digits = m.phone[start:]
      guard digits.length() >= 6 &&
        digits.length() <= 20 &&
        digits.iter().all(c => c.is_ascii_digit()) &&
        !phones.contains(m.phone) else {
        raise InvalidRecord("手机号格式不正确或已登记")
      }
      phones[m.phone] = ()
    }
  }
}

///|
/// Result of matching a barcode scanner token against barcodes and case-folded SKUs.
#derive(Eq, Debug, ToJson)
pub(all) enum ScanMatch {
  NotFound
  Ambiguous
  Matched(Product)
}

///|
// Pasted text can include a BOM, which browsers also treat as whitespace.
fn is_input_whitespace(c : Char) -> Bool {
  c.is_whitespace() || c == '\uFEFF'
}

///|
fn split_search_terms(query : String) -> Array[String] {
  let terms : Array[String] = []
  let cur = StringBuilder()
  let mut has_chars = false
  for c in query {
    if is_input_whitespace(c) {
      if has_chars {
        terms.push(cur.to_string())
        cur.reset()
        has_chars = false
      }
    } else {
      cur.write_char(c)
      has_chars = true
    }
  }
  if has_chars {
    terms.push(cur.to_string())
  }
  terms
}

///|
/// Filter products by multi-keyword conjunctive search across SKU, name, color,
/// size and barcode using `fold` for case-insensitive matching.
pub fn search_products(
  products : Array[Product],
  query : String,
  fold~ : (String) -> String = String::to_lower,
) -> Array[Product] {
  let terms = split_search_terms(fold(query))
  if terms.is_empty() {
    return products.copy()
  }
  let out : Array[Product] = []
  for p in products {
    let haystack = fold("\{p.sku} \{p.name} \{p.color} \{p.size} \{p.barcode}")
    if terms.iter().all(term => haystack.contains(term)) {
      out.push(p)
    }
  }
  out
}

///|
/// Resolve a complete barcode or case-insensitive SKU from a keyboard-wedge
/// scanner. Returns `Ambiguous` if a barcode on one item equals another item's SKU.
pub fn scan_product(
  products : Array[Product],
  code : String,
  fold~ : (String) -> String = String::to_lower,
) -> ScanMatch {
  let token = code.trim().to_owned()
  if token == "" {
    return NotFound
  }
  let target_sku = fold(token)
  let matches : Array[Product] = []
  for p in products {
    if p.barcode == token || fold(p.sku) == target_sku {
      matches.push(p)
    }
  }
  if matches.is_empty() {
    NotFound
  } else if matches.length() > 1 {
    Ambiguous
  } else {
    Matched(matches[0])
  }
}
