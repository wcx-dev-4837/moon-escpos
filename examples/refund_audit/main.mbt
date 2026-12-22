///|
/// Downstream accounting & refund workflow using only public `@escpos` and
/// `@retail` APIs: prorate an order-wide discount, execute sequential partial
/// returns without rounding arbitrage, emit a red-ink refund receipt, and
/// neutralize spreadsheet formula payloads in reconciliation CSV exports.
fn refund_workflow() -> String raise {
  let tee : @escpos.ApparelItem = {
    sku: "TS-WHT-M",
    name: "基础短袖",
    spec: "白/M",
    qty: 3,
    unit_price_cents: 333,
  }
  let socks : @escpos.ApparelItem = {
    sku: "SK-BLK-F",
    name: "精梳棉袜",
    spec: "黑/均码",
    qty: 1,
    unit_price_cents: 1,
  }
  let sale : @escpos.ApparelOrder = {
    store_name: "月光一店",
    order_no: "S-20261221-09",
    cashier: "小月",
    items: [tee, socks],
    discount_label: "满减优惠",
    discount_cents: 100,
    payment_method: "微信支付",
    return_url: "",
    ean13_code: "",
  }
  let allocations = @retail.allocate_sale_discount(sale)
  let tee_net = allocations[0].net_cents
  if tee_net + allocations[1].net_cents != 900N {
    fail("Hamilton proration failed to conserve exact net total")
  }

  let one_tee : @escpos.ApparelItem = { ..tee, qty: 1, }
  let prior : Array[@escpos.ApparelItem] = []
  let splits = []
  let mut sum = 0N
  for _ in 0..<3 {
    let step = @retail.plan_refundable_cents(sale, prior, [one_tee])
    splits.push(step)
    sum += step
    prior.push(one_tee)
  }
  if !(splits[0] <= splits[1] && splits[1] <= splits[2]) || sum != tee_net {
    fail("partial refund sequence violated anti-arbitrage or net conservation")
  }

  let refund_order : @escpos.ReturnExchangeOrder = {
    store_name: sale.store_name,
    order_no: "R-20261221-01",
    original_order_no: sale.order_no,
    cashier: sale.cashier,
    returned_items: [{ ..one_tee, unit_price_cents: splits[0].to_int(), }],
    exchange_items: [],
    payment_method: sale.payment_method,
  }
  let red_receipt = @escpos.build_return_exchange_receipt(
    refund_order,
    paper=Mm58,
  )
  if red_receipt.encode_escpos_checked().length() == 0 {
    fail("red-ink return receipt produced empty ESC/POS stream")
  }

  let csv = @retail.format_reconcile_csv([
    {
      time: "2026-12-21 15:00",
      store: "=CMD()",
      cashier: "小月",
      is_sale: false,
      order_no: refund_order.order_no,
      original_order_no: refund_order.original_order_no,
      payment_method: refund_order.payment_method,
      gross: 0N,
      discount: 0N,
      returned: splits[0],
      exchanged: 0N,
      net: -splits[0],
    },
  ])
  if !csv.contains("\"'=CMD()\"") {
    fail("reconciliation CSV failed to neutralize leading '=' formula")
  }
  "refund_audit: splits [\{splits[0]}, \{splits[1]}, \{splits[2]}] cents == \{tee_net} net | red-ink receipt & safe CSV verified"
}

///|
fn main {
  println(refund_workflow() catch { err => abort(err.to_string()) })
}
