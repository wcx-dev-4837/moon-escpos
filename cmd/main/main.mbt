///|
fn main {
  let receipt = @escpos.Receipt::new(@escpos.PaperWidth::Mm80)
  println(
    "moon-escpos initialized (paper columns: \{receipt.paper.columns()}, ops: \{receipt.ops.length()})",
  )
}
