///|
/// Errors raised while constructing a monochrome bitmap from external data.
#derive(Eq, Debug)
pub(all) suberror RasterError {
  InvalidBitmap(String)
}

///|
fn RasterMode::multipliers(self : RasterMode) -> (Int32, Int32) {
  match self {
    Normal => (1, 1)
    DoubleWidth => (2, 1)
    DoubleHeight => (1, 2)
    Quadruple => (2, 2)
  }
}

///|
/// Number of packed bytes per bitmap row (width rounded up to whole bytes).
pub fn MonoBitmap::width_bytes(self : MonoBitmap) -> Int32 {
  if self.width > 0 {
    (self.width - 1) / 8 + 1
  } else {
    0
  }
}

///|
/// Read one pixel (true = black); out-of-bounds coordinates yield false.
pub fn MonoBitmap::get_pixel(self : MonoBitmap, x : Int32, y : Int32) -> Bool {
  if x < 0 || y < 0 || x >= self.width || y >= self.height {
    return false
  }
  let offset = y.to_int64() * self.width_bytes().to_int64() +
    (x >> 3).to_int64()
  guard offset < self.data.length().to_int64() else { return false }
  let byte = self.data[offset.to_int()].to_int()
  (byte & (0x80 >> (x & 7))) != 0
}

///|
/// Build a bitmap from pre-packed MSB-first row bytes; validates dimensions
/// and that `data` holds exactly `width_bytes * height` bytes.
pub fn MonoBitmap::from_packed_bytes(
  width : Int32,
  height : Int32,
  data : Bytes,
) -> MonoBitmap raise RasterError {
  if width <= 0 || height <= 0 {
    raise RasterError::InvalidBitmap(
      "bitmap dimensions must be positive: \{width}x\{height}",
    )
  }
  let bmp : MonoBitmap = { width, height, data, }
  let expected = bmp.width_bytes().to_int64() * height.to_int64()
  if data.length().to_int64() != expected {
    raise RasterError::InvalidBitmap(
      "expected \{expected} packed bytes for \{width}x\{height}, got \{data.length()}",
    )
  }
  bmp
}

///|
/// Build a bitmap from ASCII art rows: `#`, `@`, `*`, `1` are black pixels,
/// everything else white. Each cell is upscaled to `scale x scale` dots
/// (scale clamped to 1..=8). Empty input yields a 1x1 white bitmap.
pub fn MonoBitmap::from_ascii_art(
  rows : ArrayView[String],
  scale~ : Int32 = 1,
) -> MonoBitmap {
  let s = if scale < 1 { 1 } else if scale > 8 { 8 } else { scale }
  let mut cols = 0
  for row in rows {
    let mut len = 0
    for _ in row {
      len += 1
    }
    if len > cols {
      cols = len
    }
  }
  if rows.length() == 0 || cols == 0 {
    return { width: 1, height: 1, data: b"\x00", }
  }
  let width = cols * s
  let height = rows.length() * s
  let buf = Buffer()
  for row in rows {
    let cells : Array[Bool] = []
    for c in row {
      cells.push(c == '#' || c == '@' || c == '*' || c == '1')
    }
    for _ in 0..<s {
      let mut acc = 0
      let mut nbits = 0
      for cx in 0..<cols {
        let black = if cx < cells.length() { cells[cx] } else { false }
        for _ in 0..<s {
          acc = (acc << 1) | (if black { 1 } else { 0 })
          nbits += 1
          if nbits == 8 {
            buf.write_byte(acc.to_byte())
            acc = 0
            nbits = 0
          }
        }
      }
      if nbits > 0 {
        buf.write_byte((acc << (8 - nbits)).to_byte())
      }
    }
  }
  let data = buf.to_bytes()
  { width, height, data, }
}

///|
fn pbm_tokenize(text : String) -> Array[String] {
  let tokens : Array[String] = []
  let mut cur = StringBuilder()
  let mut has_chars = false
  let mut in_comment = false
  for c in text {
    if in_comment {
      if c == '\n' || c == '\r' {
        in_comment = false
      }
      continue
    }
    if c == '#' {
      if has_chars {
        tokens.push(cur.to_string())
        cur = StringBuilder()
        has_chars = false
      }
      in_comment = true
      continue
    }
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
      if has_chars {
        tokens.push(cur.to_string())
        cur = StringBuilder()
        has_chars = false
      }
    } else {
      cur.write_char(c)
      has_chars = true
    }
  }
  if has_chars {
    tokens.push(cur.to_string())
  }
  tokens
}

///|
/// Parse Netpbm Plain PBM (`P1`) ASCII text into a bitmap (1 = black).
/// `#` line comments are stripped; pixel digits may be whitespace-separated
/// or contiguous.
pub fn MonoBitmap::from_pbm(pbm_text : String) -> MonoBitmap raise RasterError {
  let tokens = pbm_tokenize(pbm_text)
  if tokens.length() < 3 || tokens[0] != "P1" {
    raise RasterError::InvalidBitmap("missing P1 magic header")
  }
  guard parse_decimal_digits(tokens[1]) is Some(width) && width > 0 else {
    raise RasterError::InvalidBitmap("invalid PBM width: \{tokens[1]}")
  }
  guard parse_decimal_digits(tokens[2]) is Some(height) && height > 0 else {
    raise RasterError::InvalidBitmap("invalid PBM height: \{tokens[2]}")
  }
  let pixels = width.to_int64() * height.to_int64()
  let digits = StringBuilder()
  for i in 3..<tokens.length() {
    digits.write_string(tokens[i])
  }
  let pixel_text = digits.to_string()
  if pixel_text.length().to_int64() < pixels {
    raise RasterError::InvalidBitmap(
      "expected \{pixels} pixel digits, got \{pixel_text.length()}",
    )
  }
  let need = pixels.to_int()
  let buf = Buffer()
  let mut acc = 0
  let mut nbits = 0
  let mut count = 0
  for c in pixel_text {
    if count >= need {
      break
    }
    if c != '0' && c != '1' {
      raise RasterError::InvalidBitmap("invalid PBM pixel digit: \{c}")
    }
    acc = (acc << 1) | (if c == '1' { 1 } else { 0 })
    nbits += 1
    count += 1
    if nbits == 8 {
      buf.write_byte(acc.to_byte())
      acc = 0
      nbits = 0
    }
    if count % width == 0 && nbits > 0 {
      buf.write_byte((acc << (8 - nbits)).to_byte())
      acc = 0
      nbits = 0
    }
  }
  { width, height, data: buf.to_bytes(), }
}

///|
/// Crisp 16x12 crescent-moon & clothes-hanger monochrome brand icon
/// (each art cell upscaled to `scale x scale` dots, default 2).
pub fn apparel_brand_logo(scale~ : Int32 = 2) -> MonoBitmap {
  MonoBitmap::from_ascii_art(
    [
      "..#####.........", ".###............", "###.............", "###......##.....",
      "###.....#..#....", "###........#....", "###.......#.....", ".###.....#......",
      "..#####.#####...", ".......#.....#..", "......#########.", "................",
    ],
    scale~,
  )
}
