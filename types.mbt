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
    Custom(cols) => if cols > 0 { cols } else { 32 }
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
/// Paper cutter modes supported by ESC/POS (`GS V m`).
pub(all) enum CutMode {
  Full
  Partial
} derive(Show, Eq)

///|
/// Declarative intermediate representation (IR) node for a thermal receipt.
pub(all) enum ReceiptOp {
  Init
  SetAlign(Align)
  SetBold(Bool)
  SetScale(Int, Int)
  TextLine(String)
  Divider(Char)
  Feed(Int)
  QrCode(String)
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
/// Encode basic ESC/POS initialization command (`ESC @` = 0x1B 0x40) for M1 skeleton verification.
pub fn encode_init_sequence() -> Bytes {
  let buf = @buffer.new()
  buf.write_byte(b'\x1B')
  buf.write_byte(b'\x40')
  buf.to_bytes()
}
