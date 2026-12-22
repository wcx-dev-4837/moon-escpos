///|
/// Standard thermal receipt paper width presets.
#derive(Eq, Debug)
pub(all) enum PaperWidth {
  /// 58mm thermal roll (typically 32 ASCII columns / 16 CJK columns)
  Mm58
  /// 80mm thermal roll (typically 48 ASCII columns / 24 CJK columns)
  Mm80
  /// Custom character column count
  Custom(Int32)
}

///|
const MIN_PAPER_COLUMNS : Int32 = 16

///|
const MAX_PAPER_COLUMNS : Int32 = 512

///|
/// Return the printable single-width ASCII column capacity for a paper preset.
/// Custom column widths are bounded to `16..=512` to prevent degenerate wrapping
/// or unbounded line-padding allocations.
pub fn PaperWidth::columns(self : PaperWidth) -> Int32 {
  match self {
    Mm58 => 32
    Mm80 => 48
    Custom(cols) => cols.clamp(min=MIN_PAPER_COLUMNS, max=MAX_PAPER_COLUMNS)
  }
}

///|
/// Horizontal text alignment modes supported by ESC/POS (`ESC a n`).
#derive(Eq, Debug)
pub(all) enum Align {
  Left
  Center
  Right
}

///|
pub impl Show for Align with fn output(self, logger) {
  logger.write_string(
    match self {
      Left => "Left"
      Center => "Center"
      Right => "Right"
    },
  )
}

///|
/// Underline modes supported by ESC/POS (`ESC - n`).
#derive(Eq, Debug)
pub(all) enum UnderlineMode {
  NoUnderline
  Single
  Double
}

///|
pub impl Show for UnderlineMode with fn output(self, logger) {
  logger.write_string(
    match self {
      NoUnderline => "NoUnderline"
      Single => "Single"
      Double => "Double"
    },
  )
}

///|
/// Paper cutter modes supported by ESC/POS (`GS V m`).
#derive(Eq, Debug)
pub(all) enum CutMode {
  Full
  Partial
}

///|
pub impl Show for CutMode with fn output(self, logger) {
  logger.write_string(
    match self {
      Full => "Full"
      Partial => "Partial"
    },
  )
}

///|
/// 1D barcode symbologies supported by ESC/POS (`GS k m`).
#derive(Eq, Debug)
pub(all) enum BarcodeSystem {
  Ean13
  Ean8
  UpcA
  Itf
  Code128
  Code39
}

///|
pub impl Show for BarcodeSystem with fn output(self, logger) {
  logger.write_string(
    match self {
      Ean13 => "Ean13"
      Ean8 => "Ean8"
      UpcA => "UpcA"
      Itf => "Itf"
      Code128 => "Code128"
      Code39 => "Code39"
    },
  )
}

///|
/// QR code error correction levels: L (7%), M (15%), Q (25%), H (30%).
#derive(Eq, Debug)
pub(all) enum QrEcLevel {
  L
  M
  Q
  H
}

///|
pub impl Show for QrEcLevel with fn output(self, logger) {
  logger.write_string(
    match self {
      L => "L"
      M => "M"
      Q => "Q"
      H => "H"
    },
  )
}

///|
/// Cash drawer kick-out connector pin (`ESC p m`).
#derive(Eq, Debug)
pub(all) enum DrawerPin {
  Pin2
  Pin5
}

///|
pub impl Show for DrawerPin with fn output(self, logger) {
  logger.write_string(
    match self {
      Pin2 => "Pin2"
      Pin5 => "Pin5"
    },
  )
}

///|
/// Raster bit-image scaling modes (`GS v 0 m`).
#derive(Eq, Debug)
pub(all) enum RasterMode {
  Normal
  DoubleWidth
  DoubleHeight
  Quadruple
}

///|
pub impl Show for RasterMode with fn output(self, logger) {
  logger.write_string(
    match self {
      Normal => "Normal"
      DoubleWidth => "DoubleWidth"
      DoubleHeight => "DoubleHeight"
      Quadruple => "Quadruple"
    },
  )
}

///|
/// Monochrome bitmap packed MSB-first, row by row (1 = black dot).
#derive(Eq, Debug)
pub(all) struct MonoBitmap {
  width : Int32
  height : Int32
  data : Bytes
}

///|
/// Declarative intermediate representation (IR) node for a thermal receipt.
#derive(Eq, Debug)
pub(all) enum ReceiptOp {
  Init
  SetAlign(Align)
  SetBold(Bool)
  SetUnderline(UnderlineMode)
  SetInvert(Bool)
  SetScale(Int32, Int32) // width_mul (1..=2), height_mul (1..=2)
  ResetStyle
  TextLine(String)
  Divider(Char)
  KvLine(String, String)
  Row3(String, String, String) // (item/spec, quantity, amount)
  Row4(String, String, String, String) // (item/spec, unit_price, quantity, amount)
  Barcode(BarcodeSystem, String, Int32) // (system, content, height in dots)
  QrCode(String, Int32, QrEcLevel) // (content, module size 1..=8, EC level)
  Feed(Int32)
  Cut(CutMode)
  PulseDrawer(DrawerPin, Int32, Int32) // (pin, on_ms, off_ms)
  Beep(Int32, Int32) // (count, duration_unit)
  RasterImage(MonoBitmap, RasterMode)
  SelectCodePage(Int32) // ESC t n (0..=255)
  SetChineseMode(Bool) // FS & (true) / FS . (false)
}

///|
/// Receipt document ready for ESC/POS encoding or virtual rendering.
#derive(Eq, Debug)
pub(all) struct Receipt {
  paper : PaperWidth
  ops : Array[ReceiptOp]
}

///|
/// Create an initialized empty receipt for the given paper width.
pub fn Receipt::new(paper : PaperWidth) -> Receipt {
  { paper, ops: [Init], }
}

///|
/// Printable single-width ASCII column capacity of this receipt's paper.
pub fn Receipt::columns(self : Receipt) -> Int32 {
  self.paper.columns()
}

///|
/// Number of operation nodes currently in the receipt AST.
pub fn Receipt::op_count(self : Receipt) -> Int32 {
  self.ops.length()
}

///|
/// Paper width preset of this receipt.
pub fn Receipt::paper_width(self : Receipt) -> PaperWidth {
  self.paper
}

///|
/// Read-only view of the operation nodes in this receipt's AST.
pub fn Receipt::operations(self : Receipt) -> ArrayView[ReceiptOp] {
  self.ops[:]
}

///|
/// Encode basic ESC/POS initialization command (`ESC @` = 0x1B 0x40).
pub fn encode_init_sequence() -> Bytes {
  b"\x1B\x40"
}
