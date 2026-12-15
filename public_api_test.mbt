///|
test "checked encoder and CLI distinguish errors from output" {
  let valid = @escpos.ReceiptBuilder::new(Mm58).text_line("ok").build()
  assert_eq(valid.encode_escpos_checked(), valid.encode_escpos())
  let invalid = @escpos.ReceiptBuilder::new(Mm58).barcode(Ean13, "abc").build()
  let failed = try invalid.encode_escpos_checked() catch {
    InvalidEscposData(msg) => msg.contains("EAN-13")
  } noraise {
    _ => false
  }
  assert_true(failed)
  assert_eq(@escpos.run_cli_args_result(["--help"][:]), Ok(@escpos.cli_usage()))
  for args in [["--format", "bad"], ["--barcode", "abc", "--format", "hex"]] {
    assert_eq(
      @escpos.run_cli_args_result(args[:]),
      Err(@escpos.run_cli_args(args[:])),
    )
  }
}

///|
test "public return receipt links the sale and exposes the refund in cents" {
  let order : @escpos.ReturnExchangeOrder = {
    store_name: "月光服饰",
    cashier: "小月",
    order_no: "R-1",
    original_order_no: "S-1",
    returned_items: [@escpos.parse_item_spec("TS-M,T恤,M,1,69", 1)],
    exchange_items: [],
    payment_method: "微信支付",
  }
  assert_eq(order.totals().difference_cents, -6900N)
  let receipt = @escpos.build_return_exchange_receipt(order, paper=Mm58)
  assert_true(receipt.render_text().contains("S-1"))
  assert_true(receipt.render_text().contains("RMB 69.00"))
}

///|
test "public shift template and builder agree for the same ledger" {
  let cfg = @escpos.parse_cli_args(["--template", "zreport"][:])
  guard cfg.template is ZReport(report) else { fail("expected a shift report") }
  assert_eq(cfg.build_receipt(), @escpos.build_shift_settlement_receipt(report))
  assert_eq(report.totals().net_cents, 132290N)
}

///|
test "public blackbox api end-to-end apparel store pos receipt" {
  let order : @escpos.ApparelOrder = {
    store_name: "MOON APPAREL 旗舰店",
    order_no: "POS-20261209-018",
    cashier: "01",
    items: [
      {
        sku: "HD-XL-BLK",
        name: "重磅加绒连帽卫衣",
        spec: "黑色/XL",
        qty: 1,
        unit_price_cents: 29900,
      },
    ],
    discount_label: "会员立减",
    discount_cents: 3000,
    payment_method: "微信支付",
    return_url: "https://example.com/order/POS-20261209-018",
    ean13_code: "6901234567892",
  }
  let receipt = @escpos.build_apparel_receipt(order)
  let raw = receipt.encode_escpos()
  assert_true(raw.length() > 100)
  let roundtrip = @escpos.receipt_from_json_string(receipt.to_json_string())
  assert_eq(roundtrip, receipt)
  assert_true(receipt.render_text().contains("MOON APPAREL 旗舰店"))
  assert_true(receipt.render_svg().has_prefix("<svg"))
}
