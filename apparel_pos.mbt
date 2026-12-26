///|
/// Business validation shared by sales, returns and shift settlements.
#derive(Eq, Debug)
pub(all) suberror RetailError {
  InvalidRetailData(String)
}

///|
/// One sold garment line on an apparel POS order.
#derive(Eq, Debug, @json.ToJson, @json.FromJson)
pub(all) struct ApparelItem {
  sku : String
  name : String
  spec : String
  qty : Int32
  unit_price_cents : Int32
}

///|
/// A complete apparel store order ready to be laid out as a receipt.
#derive(Eq, Debug, @json.ToJson, @json.FromJson)
pub(all) struct ApparelOrder {
  store_name : String
  order_no : String
  cashier : String
  items : Array[ApparelItem]
  discount_label : String
  discount_cents : Int32
  payment_method : String
  return_url : String
  ean13_code : String
}

///|
/// Format an integer cent amount as a fixed two-decimal string (29900 -> "299.00").
pub fn format_cents(cents : Int32) -> String {
  format_amount(@bigint.BigInt::from_int(cents))
}

///|
/// An order can exceed Int64 even when each price and quantity fits Int32.
fn format_amount(cents : @bigint.BigInt) -> String {
  let abs = cents.abs()
  let yuan = abs / 100N
  let frac = abs % 100N
  let sign = if cents < 0N { "-" } else { "" }
  let decimals = frac.to_string().pad_start(2, '0')
  "\{sign}\{yuan}.\{decimals}"
}

///|
fn ApparelItem::amount(self : ApparelItem) -> @bigint.BigInt {
  @bigint.BigInt::from_int(self.qty) *
  @bigint.BigInt::from_int(self.unit_price_cents)
}

///|
fn retail_subtotal(
  items : Array[ApparelItem],
) -> @bigint.BigInt raise RetailError {
  let mut amount = 0N
  for item in items {
    guard !@fields.blank(item.sku) &&
      !@fields.blank(item.name) &&
      !@fields.blank(item.spec) else {
      raise InvalidRetailData("sku, name and spec must not be blank")
    }
    guard item.qty > 0 && item.unit_price_cents >= 0 else {
      raise InvalidRetailData(
        "\{item.sku}: expected positive qty and nonnegative unit_price_cents",
      )
    }
    amount += item.amount()
  }
  amount
}

///|
fn sale_totals(
  items : Array[ApparelItem],
  discount_cents : Int32,
) -> (@bigint.BigInt, @bigint.BigInt) raise RetailError {
  guard !items.is_empty() else {
    raise InvalidRetailData("sale items cannot be empty")
  }
  let amount = retail_subtotal(items)
  let discount = @bigint.BigInt::from_int(discount_cents)
  guard discount >= 0N && discount <= amount else {
    raise InvalidRetailData(
      "sale discount must be between zero and the subtotal",
    )
  }
  (amount, discount)
}

///|
fn apparel_header(
  paper : PaperWidth,
  with_logo : Bool,
  store : String,
  title : String,
) -> ReceiptBuilder {
  let mut b = ReceiptBuilder::new(paper).center()
  if with_logo {
    b = b.raster_image(apparel_brand_logo(scale=2))
  }
  b
  .bold(true)
  .scale(2, 2)
  .text_line(store)
  .reset_style()
  .center()
  .text_line(title)
  .left()
  .divider('-')
}

///|
fn finish_apparel(b : ReceiptBuilder, drawer : Bool, beep : Bool) -> Receipt {
  let mut result = b.feed(3).cut(Partial)
  if drawer {
    result = result.pulse_drawer()
  }
  if beep {
    result = result.beep()
  }
  result.build()
}

///|
/// Build a sales receipt with optional logo, drawer and beeper.
pub fn build_apparel_receipt(
  order : ApparelOrder,
  paper~ : PaperWidth = Mm80,
  with_logo~ : Bool = false,
  open_drawer~ : Bool = false,
  beep_on_print~ : Bool = false,
) -> Receipt {
  let mut b = apparel_header(
      paper,
      with_logo,
      order.store_name,
      "销售小票 SALES RECEIPT",
    )
    .kv_line("单号", order.order_no)
    .kv_line("收银员", order.cashier)
    .divider('-')
  let mut subtotal = 0N
  for item in order.items {
    let line_total = item.amount()
    subtotal += line_total
    b = b
      .text_line("\{item.name} (\{item.spec})")
      .row3(
        "  \{item.sku} @\{format_cents(item.unit_price_cents)}",
        "x\{item.qty}",
        format_amount(line_total),
      )
  }
  b = b.divider('-').kv_line("小计", format_amount(subtotal))
  let discount = @bigint.BigInt::from_int(order.discount_cents)
  if order.discount_cents != 0 {
    b = b.kv_line(order.discount_label, format_amount(-discount))
  }
  let total = subtotal - discount
  b = b
    .bold(true)
    .kv_line(
      "实付金额 (\{order.payment_method})",
      "RMB \{format_amount(total)}",
    )
    .reset_style()
    .divider('=')
    .center()
  if order.ean13_code != "" {
    b = b
      .barcode(Ean13, order.ean13_code, height=64)
      .text_line(order.ean13_code)
  }
  if order.return_url != "" {
    b = b
      .text_line("扫码查看退换货政策")
      .qrcode(order.return_url, module_size=6, ec=M)
  }
  finish_apparel(
    b.text_line("谢谢惠顾，欢迎再次光临！"),
    open_drawer || order.payment_method == "现金",
    beep_on_print,
  )
}
