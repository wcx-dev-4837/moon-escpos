///|
/// Line amounts and report totals are integer cents, serialized as decimal strings.
#derive(Eq, Debug, ToJson)
pub(all) struct Amounts {
  gross : @bigint.BigInt
  discount : @bigint.BigInt
  returned : @bigint.BigInt
  exchanged : @bigint.BigInt
  net : @bigint.BigInt
}

///|
/// Net sold units and undiscounted line revenue for one grouped SKU.
#derive(Eq, Debug, ToJson)
pub(all) struct ProductTotal {
  sku : String
  name : String
  units : @bigint.BigInt
  amount : @bigint.BigInt
}

///|
/// Products are ranked by net units. Per-product revenue excludes order-wide
/// discounts, which are deducted once at the receipt level.
#derive(Eq, Debug, ToJson)
pub(all) struct SalesReport {
  sales : Int32
  returns : Int32
  gross : @bigint.BigInt
  discount : @bigint.BigInt
  returned : @bigint.BigInt
  exchanged : @bigint.BigInt
  net : @bigint.BigInt
  days : Array[(String, @bigint.BigInt)]
  channels : Array[(String, @bigint.BigInt)]
  products : Array[ProductTotal]
  amounts : Array[Amounts]
}

///|
fn line_gross(item : @escpos.ApparelItem) -> @bigint.BigInt raise StoreError {
  guard !@fields.blank(item.sku) &&
    !@fields.blank(item.name) &&
    !@fields.blank(item.spec) else {
    raise InvalidRecord("商品编号、名称和规格不能为空")
  }
  guard item.qty > 0 && item.unit_price_cents >= 0 else {
    raise InvalidRecord("数量或单价无效")
  }
  @bigint.BigInt::from_int(item.qty) *
  @bigint.BigInt::from_int(item.unit_price_cents)
}

///|
fn subtotal(
  items : Array[@escpos.ApparelItem],
) -> @bigint.BigInt raise StoreError {
  let mut total = 0N
  for line in items {
    total += line_gross(line)
  }
  total
}

///|
/// Compute signed cash movement. A return is negative unless replacements
/// cost more than the returned items.
pub fn Trade::amounts(self : Trade) -> Amounts raise StoreError {
  match self {
    Sale(s) => {
      guard !s.items.is_empty() else {
        raise InvalidRecord("销售明细不能为空")
      }
      let gross = subtotal(s.items)
      let discount = @bigint.BigInt::from_int(s.discount_cents)
      guard discount >= 0N && discount <= gross else {
        raise InvalidRecord("优惠金额无效")
      }
      { gross, discount, returned: 0N, exchanged: 0N, net: gross - discount, }
    }
    Refund(r) => {
      guard !r.returned_items.is_empty() else {
        raise InvalidRecord("退回商品不能为空")
      }
      let returned = subtotal(r.returned_items)
      let exchanged = subtotal(r.exchange_items)
      {
        gross: 0N,
        discount: 0N,
        returned,
        exchanged,
        net: exchanged - returned,
      }
    }
  }
}

///|
/// Pass the local business day with each trade. No dependence on the machine's
/// clock, time zone or browser storage. Equal ranks preserve encounter order.
pub fn sales_report(
  records : Array[(String, Trade)],
  fold~ : (String) -> String = String::to_lower,
) -> SalesReport raise StoreError {
  let days : Map[String, @bigint.BigInt] = Map([])
  let channels : Map[String, @bigint.BigInt] = Map([])
  let grouped : Map[String, ProductTotal] = Map([])
  let amounts = []
  let mut sales = 0
  let mut gross = 0N
  let mut discount = 0N
  let mut returned = 0N
  let mut exchanged = 0N
  let count = (items : Array[@escpos.ApparelItem], sign : @bigint.BigInt) => {
    for line in items {
      let key = fold(@fields.trim(line.sku))
      let before = grouped.get_or_default(key, {
        sku: line.sku,
        name: line.name,
        units: 0N,
        amount: 0N,
      })
      let units = sign * @bigint.BigInt::from_int(line.qty)
      grouped[key] = {
        ..before,
        units: before.units + units,
        amount: before.amount +
        units * @bigint.BigInt::from_int(line.unit_price_cents),
      }
    }
  }
  for pair in records {
    let (day, trade) = pair
    let row = trade.amounts()
    let raw_channel = match trade {
      Sale(s) => {
        sales += 1
        count(s.items, 1N)
        s.payment_method
      }
      Refund(r) => {
        count(r.returned_items, -1N)
        count(r.exchange_items, 1N)
        r.payment_method
      }
    }
    let channel = @fields.trim(raw_channel)
    guard channel != "" else { raise InvalidRecord("支付方式不能为空") }
    gross += row.gross
    discount += row.discount
    returned += row.returned
    exchanged += row.exchanged
    days[day] = days.get_or_default(day, 0N) + row.net
    channels[channel] = channels.get_or_default(channel, 0N) + row.net
    amounts.push(row)
  }
  let products = FixedArray::from_iter(grouped.values())
  products.stable_sort_by((a, b) => b.units.compare(a.units))
  {
    sales,
    returns: records.length() - sales,
    gross,
    discount,
    returned,
    exchanged,
    net: gross - discount - returned + exchanged,
    days: days.to_array(),
    channels: channels.to_array(),
    products: products.iter().to_array(),
    amounts,
  }
}

///|
/// One reconciliation or confirmed-sales ledger row ready for RFC-4180 CSV export.
#derive(Eq, Debug, FromJson, ToJson)
pub(all) struct CsvRow {
  time : String
  store : String
  cashier : String
  is_sale : Bool
  order_no : String
  original_order_no : String
  payment_method : String
  gross : @bigint.BigInt
  discount : @bigint.BigInt
  returned : @bigint.BigInt
  exchanged : @bigint.BigInt
  net : @bigint.BigInt
}

///|
/// Format arbitrary-precision integer cents as a signed two-decimal yuan string.
pub fn format_yuan_cents(cents : @bigint.BigInt) -> String {
  let abs = cents.abs()
  let whole = abs / 100N
  let frac = (abs % 100N).to_string().pad_start(2, '0')
  let sign = if cents < 0N { "-" } else { "" }
  "\{sign}\{whole}.\{frac}"
}

///|
fn csv_needs_formula_prefix(value : String) -> Bool {
  for c in value {
    if c < ' ' || is_input_whitespace(c) {
      continue
    }
    return c == '=' ||
      c == '+' ||
      c == '@' ||
      c == '-' ||
      c == '＝' ||
      c == '＋' ||
      c == '＠' ||
      c == '－'
  }
  false
}

///|
fn csv_quote_safe(value : String) -> String {
  let safe = if csv_needs_formula_prefix(value) { "'" + value } else { value }
  "\"" + safe.replace_all(old="\"", new="\"\"") + "\""
}

///|
fn csv_header_cell(value : String) -> String {
  if csv_needs_formula_prefix(value) || value.contains_any(chars=",\"\r\n") {
    csv_quote_safe(value)
  } else {
    value
  }
}

///|
/// Format reconciliation or confirmed-sales rows as UTF-8 BOM + CRLF CSV,
/// neutralizing spreadsheet formula triggers (`=`, `+`, `@`, `-` and fullwidth variants).
pub fn format_reconcile_csv(
  rows : Array[CsvRow],
  timestamp_header~ : String = "保存时间（本地）",
) -> String {
  let sb = StringBuilder()
  sb.write_char('\uFEFF')
  sb.write_string(csv_header_cell(timestamp_header))
  sb.write_string(
    ",门店,收银员,类型,单号,原单号,支付方式,销售额（元）,优惠（元）,退回（元）,换入（元）,净额（元）\r\n",
  )
  for row in rows {
    let kind = if row.is_sale { "销售" } else { "退换货" }
    let text_cols = [
      csv_quote_safe(row.time),
      csv_quote_safe(row.store),
      csv_quote_safe(row.cashier),
      csv_quote_safe(kind),
      csv_quote_safe(row.order_no),
      csv_quote_safe(row.original_order_no),
      csv_quote_safe(row.payment_method),
    ]
    let money_cols = [
      format_yuan_cents(row.gross),
      format_yuan_cents(row.discount),
      format_yuan_cents(row.returned),
      format_yuan_cents(row.exchanged),
      format_yuan_cents(row.net),
    ]
    for i, col in text_cols {
      if i > 0 {
        sb.write_char(',')
      }
      sb.write_string(col)
    }
    for col in money_cols {
      sb.write_char(',')
      sb.write_string(col)
    }
    sb.write_string("\r\n")
  }
  sb.to_string()
}
