///|
/// Quantities are positive. Return prices are refundable cents per unit
/// after allocating any original discounts. The payment method settles the difference.
#derive(Eq, Debug, @json.ToJson, @json.FromJson)
pub(all) struct ReturnExchangeOrder {
  store_name : String
  order_no : String
  original_order_no : String
  cashier : String
  returned_items : Array[ApparelItem]
  exchange_items : Array[ApparelItem]
  payment_method : String
}

///|
/// Exact cent totals for returned lines, replacements and their signed difference.
#derive(Eq, Debug)
pub(all) struct ReturnTotals {
  returned_cents : @bigint.BigInt
  exchange_cents : @bigint.BigInt
  /// Positive for payment due, negative for a refund.
  difference_cents : @bigint.BigInt
}

///|
fn return_totals(
  returns : Array[ApparelItem],
  exchanges : Array[ApparelItem],
) -> ReturnTotals raise RetailError {
  guard !returns.is_empty() else {
    raise InvalidRetailData("returned_items must contain at least one item")
  }
  let returned_cents = retail_subtotal(returns)
  let exchange_cents = retail_subtotal(exchanges)
  {
    returned_cents,
    exchange_cents,
    difference_cents: exchange_cents - returned_cents,
  }
}

///|
/// Validate required fields and compute signed cent totals for a return or exchange.
pub fn ReturnExchangeOrder::totals(
  self : ReturnExchangeOrder,
) -> ReturnTotals raise RetailError {
  guard !@fields.blank(self.store_name) &&
    !@fields.blank(self.cashier) &&
    !@fields.blank(self.order_no) &&
    !@fields.blank(self.original_order_no) &&
    !@fields.blank(self.payment_method) else {
    raise InvalidRetailData(
      "return requires store_name, cashier, order_no, original_order_no and payment_method",
    )
  }
  return_totals(self.returned_items, self.exchange_items)
}

///|
fn print_adjustments(
  builder : ReceiptBuilder,
  items : Array[ApparelItem],
  sign : String,
) -> ReceiptBuilder {
  let mut b = builder
  for item in items {
    let amount = item.amount()
    b = b
      .text_line("\{item.name} (\{item.spec})")
      .row3(
        "\{item.sku} @\{format_cents(item.unit_price_cents)}",
        "\{sign}x\{item.qty}",
        if amount == 0N {
          "0.00"
        } else {
          sign + format_amount(amount)
        },
      )
  }
  b
}

///|
/// Print a signed reversal, optional replacements and the net refund or payment.
pub fn build_return_exchange_receipt(
  order : ReturnExchangeOrder,
  paper~ : PaperWidth = Mm80,
  with_logo~ : Bool = false,
  open_drawer~ : Bool = false,
  beep_on_print~ : Bool = false,
) -> Receipt raise RetailError {
  let totals = order.totals()
  let due = totals.difference_cents
  let mut b = apparel_header(
      paper,
      with_logo,
      order.store_name,
      "退换货红字冲销单 RETURN",
    )
    .kv_line("退换单号", order.order_no)
    .kv_line("原销售单号", order.original_order_no)
    .kv_line("收银员", order.cashier)
    .divider('-')
    .bold(true)
    .text_line("退回商品")
    .bold(false)
  b = print_adjustments(b, order.returned_items, "-").kv_line(
    "退回小计",
    format_amount(-totals.returned_cents),
  )
  if !order.exchange_items.is_empty() {
    b = b.divider('-').bold(true).text_line("换新商品").bold(false)
    b = print_adjustments(b, order.exchange_items, "+").kv_line(
      "换新小计",
      format_amount(totals.exchange_cents),
    )
  }
  b = b.divider('=').bold(true)
  if due < 0N {
    b = b
      .kv_line("应退金额", "RMB " + format_amount(-due))
      .bold(false)
      .kv_line("原路退款", order.payment_method)
  } else if due > 0N {
    b = b
      .kv_line("需补差价", "RMB " + format_amount(due))
      .bold(false)
      .kv_line("补款方式", order.payment_method)
  } else {
    b = b.kv_line("无需补退", "RMB 0.00").bold(false)
  }
  b = b
    .divider('-')
    .feed(1)
    .text_line("店长签字 ______________")
    .feed(1)
    .text_line("顾客签字 ______________")
  finish_apparel(
    b,
    open_drawer || (order.payment_method == "现金" && due != 0N),
    beep_on_print,
  )
}
