///|
fn main {
  let order : @escpos.ApparelOrder = {
    store_name: "MOON APPAREL 旗舰店",
    order_no: "POS-20261209-018",
    cashier: "小月 (工号 007)",
    items: [
      {
        sku: "HD-XL-BLK",
        name: "重磅加绒连帽卫衣",
        spec: "黑色/XL",
        qty: 1,
        unit_price_cents: 29900,
      },
      {
        sku: "JN-L-BLU",
        name: "直筒牛仔长裤",
        spec: "复古蓝/L",
        qty: 1,
        unit_price_cents: 25900,
      },
      {
        sku: "TS-M-WHT",
        name: "纯棉基础短袖T恤",
        spec: "白色/M",
        qty: 2,
        unit_price_cents: 6900,
      },
    ],
    discount_label: "会员立减",
    discount_cents: 6000,
    payment_method: "微信支付",
    return_url: "https://example.com/order/POS-20261209-018",
    ean13_code: "6901234567892",
  }
  let receipt = @escpos.build_apparel_receipt(order)
  println(receipt.render_text())
  let escpos_bytes = receipt.encode_escpos()
  let svg = receipt.render_svg()
  let json = receipt.to_json_string()
  println("columns: \{receipt.columns()}, ops: \{receipt.op_count()}")
  println("ESC/POS bytes: \{escpos_bytes.length()}")
  println("SVG length: \{svg.length()}")
  println("JSON length: \{json.length()}")
}
