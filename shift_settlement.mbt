///|
/// The shift ledger needs only the time, payment channel and priced lines.
#derive(Eq, Debug, @json.ToJson, @json.FromJson)
pub(all) struct ShiftSale {
  time : String
  payment_method : String
  items : Array[ApparelItem]
  discount_cents : Int32
}

///|
/// One return or exchange recorded within a cashier shift.
#derive(Eq, Debug, @json.ToJson, @json.FromJson)
pub(all) struct ShiftReturn {
  time : String
  payment_method : String
  returned_items : Array[ApparelItem]
  exchange_items : Array[ApparelItem]
}

///|
/// Local timestamps use YYYY-MM-DD HH:MM or YYYY-MM-DD HH:MM:SS.
/// Missing shift boundaries default to the first and last transactions.
#derive(Eq, Debug, @json.ToJson, @json.FromJson)
pub(all) struct ShiftSettlementReport {
  store_name : String
  cashier : String
  shift_start : String?
  shift_end : String?
  sales : Array[ShiftSale]
  returns : Array[ShiftReturn]
}

///|
/// Exact cent totals, per-channel net movements and positive net SKU rankings for a shift.
#derive(Eq, Debug)
pub(all) struct ShiftTotals {
  shift_start : String
  shift_end : String
  sale_count : Int32
  return_count : Int32
  gross_sales_cents : @bigint.BigInt
  discount_cents : @bigint.BigInt
  returned_cents : @bigint.BigInt
  exchange_cents : @bigint.BigInt
  net_cents : @bigint.BigInt
  channel_cents : Map[String, @bigint.BigInt]
  /// Positive net quantities, descending by quantity then ascending by SKU.
  best_sellers : Array[(String, @bigint.BigInt)]
}

///|
fn shift_time(raw : String) -> String raise RetailError {
  let s = if raw.length() == 16 { raw + ":00" } else { raw }
  let invalid = InvalidRetailData(
    "invalid local time '\{raw}', expected YYYY-MM-DD HH:MM[:SS]",
  )
  guard s.length() == 19 &&
    s.char_length_eq(19) &&
    s[4:5] == "-" &&
    s[7:8] == "-" &&
    s[10:11] == " " &&
    s[13:14] == ":" &&
    s[16:17] == ":" else {
    raise invalid
  }
  guard parse_decimal_digits(s[:4]) is Some(year) &&
    year > 0 &&
    parse_decimal_digits(s[5:7]) is Some(month) &&
    month >= 1 &&
    month <= 12 &&
    parse_decimal_digits(s[8:10]) is Some(day) &&
    parse_decimal_digits(s[11:13]) is Some(hour) &&
    hour < 24 &&
    parse_decimal_digits(s[14:16]) is Some(minute) &&
    minute < 60 &&
    parse_decimal_digits(s[17:]) is Some(second) &&
    second < 60 else {
    raise invalid
  }
  let days = match month {
    2 =>
      if year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) {
        29
      } else {
        28
      }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
  guard day >= 1 && day <= days else { raise invalid }
  s
}

///|
fn add_units(
  counts : Map[String, @bigint.BigInt],
  spellings : Map[String, String],
  items : Array[ApparelItem],
  sign : @bigint.BigInt,
) -> Unit {
  for item in items {
    let sku = @fields.trim(item.sku)
    let key = sku.to_lower()
    let label = spellings.get_or_default(key, sku)
    spellings[key] = label
    counts[label] = counts.get_or_default(label, 0N) +
      sign * @bigint.BigInt::from_int(item.qty)
  }
}

///|
/// Reconcile signed payment movements and net units without narrowing totals.
pub fn ShiftSettlementReport::totals(
  self : ShiftSettlementReport,
) -> ShiftTotals raise RetailError {
  guard !@fields.blank(self.store_name) && !@fields.blank(self.cashier) else {
    raise InvalidRetailData("shift requires store_name and cashier")
  }
  let mut first = ""
  let mut last = ""
  let channels : Map[String, @bigint.BigInt] = {
    "微信支付": 0N,
    "支付宝": 0N,
    "现金": 0N,
    "银行卡": 0N,
  }
  let record = (time : String, raw_channel : String, amount : @bigint.BigInt) => {
    let channel = @fields.trim(raw_channel)
    guard channel != "" else {
      raise InvalidRetailData("missing payment_method")
    }
    let at = shift_time(time)
    if first == "" || at < first {
      first = at
    }
    if at > last {
      last = at
    }
    channels[channel] = channels.get_or_default(channel, 0N) + amount
  }
  let units : Map[String, @bigint.BigInt] = Map([])
  // Group ASCII SKU variants while retaining the first spelling for display and tie-breaking.
  let spellings : Map[String, String] = Map([])
  let mut gross = 0N
  let mut discounts = 0N
  let mut returned = 0N
  let mut exchanged = 0N
  for sale in self.sales {
    let (amount, discount) = sale_totals(sale.items, sale.discount_cents)
    gross += amount
    discounts += discount
    record(sale.time, sale.payment_method, amount - discount)
    add_units(units, spellings, sale.items, 1N)
  }
  for entry in self.returns {
    let totals = return_totals(entry.returned_items, entry.exchange_items)
    returned += totals.returned_cents
    exchanged += totals.exchange_cents
    record(entry.time, entry.payment_method, totals.difference_cents)
    add_units(units, spellings, entry.returned_items, -1N)
    add_units(units, spellings, entry.exchange_items, 1N)
  }
  let start = match self.shift_start {
    Some(s) => shift_time(s)
    None => first
  }
  let end_ = match self.shift_end {
    Some(s) => shift_time(s)
    None => last
  }
  guard start != "" && end_ != "" else {
    raise InvalidRetailData("an empty shift requires shift_start and shift_end")
  }
  guard start <= end_ && (first == "" || (start <= first && end_ >= last)) else {
    raise InvalidRetailData(
      "invalid shift interval or transaction outside shift",
    )
  }
  let ranked = units.to_array().filter(pair => pair.1 > 0N)
  ranked.sort_by((a, b) => {
    if a.1 == b.1 {
      a.0.lexical_compare(b.0)
    } else {
      b.1.compare(a.1)
    }
  })
  {
    shift_start: start,
    shift_end: end_,
    sale_count: self.sales.length(),
    return_count: self.returns.length(),
    gross_sales_cents: gross,
    discount_cents: discounts,
    returned_cents: returned,
    exchange_cents: exchanged,
    net_cents: gross - discounts - returned + exchanged,
    channel_cents: channels,
    best_sellers: ranked,
  }
}

///|
/// Print a Z-report. Cash activity alone never triggers a drawer pulse.
pub fn build_shift_settlement_receipt(
  report : ShiftSettlementReport,
  paper~ : PaperWidth = Mm80,
  with_logo~ : Bool = false,
  open_drawer~ : Bool = false,
  beep_on_print~ : Bool = false,
) -> Receipt raise RetailError {
  let t = report.totals()
  let mut b = apparel_header(
      paper,
      with_logo,
      report.store_name,
      "交接班日结单 Z-REPORT",
    )
    .kv_line("收银员", report.cashier)
    .kv_line("班次开始", t.shift_start)
    .kv_line("班次结束", t.shift_end)
    .divider('-')
    .kv_line("销售笔数", t.sale_count.to_string())
    .kv_line("退换笔数", t.return_count.to_string())
    .kv_line("销售毛额", format_amount(t.gross_sales_cents))
    .kv_line("折扣总额", format_amount(-t.discount_cents))
    .kv_line("退回金额", format_amount(-t.returned_cents))
    .kv_line("换新金额", format_amount(t.exchange_cents))
    .bold(true)
    .kv_line("净实收总额", "RMB " + format_amount(t.net_cents))
    .bold(false)
    .divider('=')
    .bold(true)
    .text_line("分渠道对账")
    .bold(false)
  for channel, amount in t.channel_cents {
    b = b.kv_line(channel, format_amount(amount))
  }
  b = b
    .divider('-')
    .bold(true)
    .text_line("热销 SKU 排行 (净件数)")
    .bold(false)
  if t.best_sellers.is_empty() {
    b = b.text_line("暂无净销量")
  }
  for i, pair in t.best_sellers {
    b = b.kv_line("\{i + 1}. \{pair.0}", "x\{pair.1}")
  }
  b = b
    .divider('-')
    .feed(1)
    .text_line("交班人 ______________")
    .feed(1)
    .text_line("接班人 ______________")
  finish_apparel(b, open_drawer, beep_on_print)
}
