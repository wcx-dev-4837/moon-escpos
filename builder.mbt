///|
/// Chainable fluent builder producing a declarative `Receipt` IR document.
#derive(Eq, Debug)
pub struct ReceiptBuilder {
  paper : PaperWidth
  ops : Array[ReceiptOp]
}

///|
/// Start a new builder for the given paper width (emits `Init` first).
pub fn ReceiptBuilder::new(paper : PaperWidth) -> ReceiptBuilder {
  { paper, ops: [Init], }
}

///|
fn ReceiptBuilder::push(
  self : ReceiptBuilder,
  op : ReceiptOp,
) -> ReceiptBuilder {
  self.ops.push(op)
  self
}

///|
/// Set horizontal alignment for subsequent text.
pub fn ReceiptBuilder::align(
  self : ReceiptBuilder,
  a : Align,
) -> ReceiptBuilder {
  self.push(SetAlign(a))
}

///|
/// Shorthand for left alignment.
pub fn ReceiptBuilder::left(self : ReceiptBuilder) -> ReceiptBuilder {
  self.align(Left)
}

///|
/// Shorthand for center alignment.
pub fn ReceiptBuilder::center(self : ReceiptBuilder) -> ReceiptBuilder {
  self.align(Center)
}

///|
/// Shorthand for right alignment.
pub fn ReceiptBuilder::right(self : ReceiptBuilder) -> ReceiptBuilder {
  self.align(Right)
}

///|
/// Toggle bold printing.
pub fn ReceiptBuilder::bold(self : ReceiptBuilder, on : Bool) -> ReceiptBuilder {
  self.push(SetBold(on))
}

///|
/// Set underline mode.
pub fn ReceiptBuilder::underline(
  self : ReceiptBuilder,
  mode : UnderlineMode,
) -> ReceiptBuilder {
  self.push(SetUnderline(mode))
}

///|
/// Toggle black-on-white inverted printing.
pub fn ReceiptBuilder::invert(
  self : ReceiptBuilder,
  on : Bool,
) -> ReceiptBuilder {
  self.push(SetInvert(on))
}

///|
/// Set character scale multipliers (each clamped to 1..=2).
pub fn ReceiptBuilder::scale(
  self : ReceiptBuilder,
  width_mul : Int32,
  height_mul : Int32,
) -> ReceiptBuilder {
  let w = width_mul.clamp(min=1, max=2)
  let h = height_mul.clamp(min=1, max=2)
  self.push(SetScale(w, h))
}

///|
/// Reset all style attributes to printer defaults.
pub fn ReceiptBuilder::reset_style(self : ReceiptBuilder) -> ReceiptBuilder {
  self.push(ResetStyle)
}

///|
/// Append a plain text line.
pub fn ReceiptBuilder::text_line(
  self : ReceiptBuilder,
  text : String,
) -> ReceiptBuilder {
  self.push(TextLine(text))
}

///|
/// Append an empty line.
pub fn ReceiptBuilder::empty_line(self : ReceiptBuilder) -> ReceiptBuilder {
  self.push(TextLine(""))
}

///|
/// Append a full-width divider made of the given character.
pub fn ReceiptBuilder::divider(
  self : ReceiptBuilder,
  c : Char,
) -> ReceiptBuilder {
  self.push(Divider(c))
}

///|
/// Append a key/value line laid out across the paper width.
pub fn ReceiptBuilder::kv_line(
  self : ReceiptBuilder,
  left : String,
  right : String,
) -> ReceiptBuilder {
  self.push(KvLine(left, right))
}

///|
/// Append a 3-column retail detail row (item/spec, qty, amount).
pub fn ReceiptBuilder::row3(
  self : ReceiptBuilder,
  name : String,
  qty : String,
  price : String,
) -> ReceiptBuilder {
  self.push(Row3(name, qty, price))
}

///|
/// Append a 4-column retail detail row (item/spec, unit price, qty, amount).
pub fn ReceiptBuilder::row4(
  self : ReceiptBuilder,
  name : String,
  unit_price : String,
  qty : String,
  price : String,
) -> ReceiptBuilder {
  self.push(Row4(name, unit_price, qty, price))
}

///|
/// Append a 1D barcode with optional height in dots (default 64, clamped to 1..=255).
pub fn ReceiptBuilder::barcode(
  self : ReceiptBuilder,
  system : BarcodeSystem,
  data : String,
  height~ : Int32 = 64,
) -> ReceiptBuilder {
  let h = height.clamp(min=1, max=255)
  self.push(Barcode(system, data, h))
}

///|
/// Append a QR code (default module_size=6 clamped to 1..=8, default ec=M).
pub fn ReceiptBuilder::qrcode(
  self : ReceiptBuilder,
  data : String,
  module_size~ : Int32 = 6,
  ec~ : QrEcLevel = M,
) -> ReceiptBuilder {
  let size = module_size.clamp(min=1, max=8)
  self.push(QrCode(data, size, ec))
}

///|
/// Feed `n` blank lines (negative counts treated as 0).
pub fn ReceiptBuilder::feed(self : ReceiptBuilder, n : Int32) -> ReceiptBuilder {
  self.push(Feed(n.max(0)))
}

///|
/// Cut the paper.
pub fn ReceiptBuilder::cut(
  self : ReceiptBuilder,
  mode : CutMode,
) -> ReceiptBuilder {
  self.push(Cut(mode))
}

///|
/// Pulse the cash drawer kick-out pin (on/off times in ms, clamped to 2..=510).
pub fn ReceiptBuilder::pulse_drawer(
  self : ReceiptBuilder,
  pin~ : DrawerPin = Pin2,
  on_ms~ : Int32 = 100,
  off_ms~ : Int32 = 200,
) -> ReceiptBuilder {
  let on = on_ms.clamp(min=2, max=510)
  let off = off_ms.clamp(min=2, max=510)
  self.push(PulseDrawer(pin, on, off))
}

///|
/// Sound the printer beeper (count and duration unit each clamped to 1..=9).
pub fn ReceiptBuilder::beep(
  self : ReceiptBuilder,
  count~ : Int32 = 2,
  duration_unit~ : Int32 = 2,
) -> ReceiptBuilder {
  let c = count.clamp(min=1, max=9)
  let d = duration_unit.clamp(min=1, max=9)
  self.push(Beep(c, d))
}

///|
/// Append a monochrome raster bit image with the given scaling mode.
pub fn ReceiptBuilder::raster_image(
  self : ReceiptBuilder,
  bitmap : MonoBitmap,
  mode~ : RasterMode = Normal,
) -> ReceiptBuilder {
  self.push(RasterImage(bitmap, mode))
}

///|
/// Select a single-byte printer character code table (`ESC t n`, clamped to 0..=255).
pub fn ReceiptBuilder::code_page(
  self : ReceiptBuilder,
  page : Int32,
) -> ReceiptBuilder {
  self.push(SelectCodePage(page.clamp(min=0, max=255)))
}

///|
/// Enable (`FS &`) or cancel (`FS .`) the printer's multibyte Chinese character mode.
pub fn ReceiptBuilder::chinese_mode(
  self : ReceiptBuilder,
  enabled : Bool,
) -> ReceiptBuilder {
  self.push(SetChineseMode(enabled))
}

///|
/// Finalize into an immutable `Receipt` document (clones operation buffer).
pub fn ReceiptBuilder::build(self : ReceiptBuilder) -> Receipt {
  { paper: self.paper, ops: self.ops.copy(), }
}
