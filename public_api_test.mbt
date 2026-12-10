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
