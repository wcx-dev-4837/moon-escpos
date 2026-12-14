///|
/// One sold garment line on an apparel POS order.
#derive(Eq, Debug)
pub(all) struct ApparelItem {
  sku : String
  name : String
  spec : String
  qty : Int32
  unit_price_cents : Int32
}

///|
/// A complete apparel store order ready to be laid out as a receipt.
#derive(Eq, Debug)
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
  let negative = cents < 0
  let abs = if negative { -cents } else { cents }
  let yuan = abs / 100
  let frac = abs % 100
  let sb = StringBuilder()
  if negative {
    sb.write_char('-')
  }
  sb.write_string(yuan.to_string())
  sb.write_char('.')
  if frac < 10 {
    sb.write_char('0')
  }
  sb.write_string(frac.to_string())
  sb.to_string()
}

///|
/// Build a full retail receipt for an apparel order: header, item rows,
/// totals, payment info, EAN-13 barcode, return QR code, feed and cut.
/// Optional peripherals: brand logo raster above the store name, cash
/// drawer kick (also automatic for 现金 payments), and a confirmation beep.
pub fn build_apparel_receipt(
  order : ApparelOrder,
  paper~ : PaperWidth = Mm80,
  with_logo~ : Bool = false,
  open_drawer~ : Bool = false,
  beep_on_print~ : Bool = false,
) -> Receipt {
  let mut b = ReceiptBuilder::new(paper).center()
  if with_logo {
    b = b.raster_image(apparel_brand_logo(scale=2))
  }
  b = b
    .bold(true)
    .scale(2, 2)
    .text_line(order.store_name)
    .reset_style()
    .center()
    .text_line("销售小票 SALES RECEIPT")
    .left()
    .divider('-')
    .kv_line("单号", order.order_no)
    .kv_line("收银员", order.cashier)
    .divider('-')
  let mut subtotal = 0
  for item in order.items {
    let line_total = item.qty * item.unit_price_cents
    subtotal += line_total
    b = b
      .text_line("\{item.name} (\{item.spec})")
      .row3(
        "  \{item.sku} @\{format_cents(item.unit_price_cents)}",
        "x\{item.qty}",
        format_cents(line_total),
      )
  }
  b = b.divider('-').kv_line("小计", format_cents(subtotal))
  if order.discount_cents != 0 {
    b = b.kv_line(order.discount_label, format_cents(-order.discount_cents))
  }
  let total = subtotal - order.discount_cents
  b = b
    .bold(true)
    .kv_line(
      "实付金额 (\{order.payment_method})",
      "RMB \{format_cents(total)}",
    )
    .reset_style()
    .divider('=')
    .center()
  if order.ean13_code != "" {
    b = b
      .barcode(Ean13, order.ean13_code, height=64)
      .text_line(order.ean13_code)
  }
  b = b
    .text_line("扫码查看退换货政策")
    .qrcode(order.return_url, module_size=6, ec=M)
    .text_line("谢谢惠顾，欢迎再次光临！")
    .feed(3)
    .cut(Partial)
  if open_drawer || order.payment_method == "现金" {
    b = b.pulse_drawer()
  }
  if beep_on_print {
    b = b.beep()
  }
  b.build()
}
