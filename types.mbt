///|
/// Standard thermal receipt paper width presets.
pub(all) enum PaperWidth {
  /// 58mm thermal roll (typically 32 ASCII columns / 16 CJK columns)
  Mm58
  /// 80mm thermal roll (typically 48 ASCII columns / 24 CJK columns)
  Mm80
  /// Custom character column count
  Custom(Int)
} derive(Show, Eq)

///|
/// Return the printable single-width ASCII column capacity for a paper preset.
pub fn PaperWidth::columns(self : PaperWidth) -> Int {
  match self {
    Mm58 => 32
    Mm80 => 48
    Custom(cols) => if cols < 16 { 16 } else { cols }
  }
}

///|
/// Horizontal text alignment modes supported by ESC/POS (`ESC a n`).
pub(all) enum Align {
  Left
  Center
  Right
} derive(Show, Eq)

///|
/// Underline modes supported by ESC/POS (`ESC - n`).
pub(all) enum UnderlineMode {
  NoUnderline
  Single
  Double
} derive(Show, Eq)

///|
/// Paper cutter modes supported by ESC/POS (`GS V m`).
pub(all) enum CutMode {
  Full
  Partial
} derive(Show, Eq)

///|
/// 1D barcode symbologies supported by ESC/POS (`GS k m`).
pub(all) enum BarcodeSystem {
  Ean13
  Code128
  Code39
} derive(Show, Eq)

///|
/// QR code error correction levels: L (7%), M (15%), Q (25%), H (30%).
pub(all) enum QrEcLevel {
  L
  M
  Q
  H
} derive(Show, Eq)

///|
/// Declarative intermediate representation (IR) node for a thermal receipt.
pub(all) enum ReceiptOp {
  Init
  SetAlign(Align)
  SetBold(Bool)
  SetUnderline(UnderlineMode)
  SetInvert(Bool)
  SetScale(Int, Int) // width_mul (1..=2), height_mul (1..=2)
  ResetStyle
  TextLine(String)
  Divider(Char)
  KvLine(String, String)
  Row3(String, String, String) // (item/spec, quantity, amount)
  Barcode(BarcodeSystem, String, Int) // (system, content, height in dots)
  QrCode(String, Int, QrEcLevel) // (content, module size 1..=8, EC level)
  Feed(Int)
  Cut(CutMode)
} derive(Show, Eq)

///|
/// Immutable receipt document ready for ESC/POS encoding or virtual rendering.
pub struct Receipt {
  paper : PaperWidth
  ops : Array[ReceiptOp]
} derive(Show, Eq)

///|
/// Create an initialized empty receipt for the given paper width.
pub fn Receipt::new(paper : PaperWidth) -> Receipt {
  { paper, ops: [Init] }
}

///|
/// Printable single-width ASCII column capacity of this receipt's paper.
pub fn Receipt::columns(self : Receipt) -> Int {
  self.paper.columns()
}

///|
/// Number of operation nodes currently in the receipt AST.
pub fn Receipt::op_count(self : Receipt) -> Int {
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
/// Encode basic ESC/POS initialization command (`ESC @` = 0x1B 0x40) for M1 skeleton verification.
pub fn encode_init_sequence() -> Bytes {
  let buf = @buffer.new()
  buf.write_byte(b'\x1B')
  buf.write_byte(b'\x40')
  buf.to_bytes()
}
