///|
fn main {
  let receipt = @escpos.ReceiptBuilder::new(@escpos.PaperWidth::Mm80)
    .center()
    .bold(true)
    .scale(2, 2)
    .text_line("MOON APPAREL 旗舰店")
    .reset_style()
    .divider('-')
    .row3("重磅加绒连帽卫衣 (黑色/XL)", "x1", "299.00")
    .row3("直筒牛仔长裤 (复古蓝/L)", "x1", "259.00")
    .divider('-')
    .kv_line("实付金额 (微信支付)", "RMB 498.00")
    .qrcode("https://example.com/order/POS-20261209-018")
    .feed(3)
    .cut(@escpos.CutMode::Partial)
    .build()
  println(
    "moon-escpos apparel demo receipt built (columns: \{receipt.columns()}, ops: \{receipt.op_count()})",
  )
}
