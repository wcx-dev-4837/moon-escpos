///|
/// Errors raised while constructing a monochrome bitmap from external data.
#derive(Eq, Debug)
pub(all) suberror RasterError {
  InvalidBitmap(String)
}

///|
/// Halftoning strategies for turning 8-bit grayscale samples into 1-bit dots.
#derive(Eq, Debug)
pub(all) enum DitherMode {
  /// Fixed cutoff: a pixel is black when its luminance is below
  /// `cutoff.clamp(min=0, max=256)` (grayscale 0 = black, 255 = white).
  Threshold(Int32)
  /// Floyd-Steinberg error diffusion to 4 neighbors (7/16, 3/16, 5/16, 1/16).
  FloydSteinberg
  /// Atkinson error diffusion to 6 neighbors (1/8 each, discarding 2/8).
  Atkinson
}

///|
pub impl Show for DitherMode with fn output(self, logger) {
  logger.write_string(
    match self {
      Threshold(cutoff) => "Threshold(\{cutoff})"
      FloydSteinberg => "FloydSteinberg"
      Atkinson => "Atkinson"
    },
  )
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
const MAX_RASTER_WIDTH : Int32 = 4096

///|
const MAX_RASTER_HEIGHT : Int32 = 16384

///|
const MAX_RASTER_PIXELS : Int64 = 4194304L

///|
const MAX_NETPBM_TEXT_UNITS : Int32 = 16777216

///|
fn validate_raster_dimensions(
  width : Int32,
  height : Int32,
) -> Int64 raise RasterError {
  if width <= 0 || height <= 0 {
    raise RasterError::InvalidBitmap(
      "bitmap dimensions must be positive: \{width}x\{height}",
    )
  }
  if width > MAX_RASTER_WIDTH || height > MAX_RASTER_HEIGHT {
    raise RasterError::InvalidBitmap(
      "bitmap dimensions exceed budget (\{MAX_RASTER_WIDTH}x\{MAX_RASTER_HEIGHT}): \{width}x\{height}",
    )
  }
  let pixels = width.to_int64() * height.to_int64()
  if pixels > MAX_RASTER_PIXELS {
    raise RasterError::InvalidBitmap(
      "bitmap pixel count exceeds budget (\{MAX_RASTER_PIXELS}): \{pixels}",
    )
  }
  pixels
}

///|
/// Build a bitmap from pre-packed MSB-first row bytes; validates dimensions,
/// pixel budgets, and that `data` holds exactly `width_bytes * height` bytes.
pub fn MonoBitmap::from_packed_bytes(
  width : Int32,
  height : Int32,
  data : Bytes,
) -> MonoBitmap raise RasterError {
  ignore(validate_raster_dimensions(width, height))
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
  if pbm_text.length() > MAX_NETPBM_TEXT_UNITS {
    raise RasterError::InvalidBitmap("PBM input exceeds size budget")
  }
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
  let pixels = validate_raster_dimensions(width, height)
  let digits = StringBuilder()
  for i in 3..<tokens.length() {
    digits.write_string(tokens[i])
  }
  let pixel_text = digits.to_string()
  if pixel_text.length().to_int64() != pixels {
    raise RasterError::InvalidBitmap(
      "expected \{pixels} pixel digits, got \{pixel_text.length()}",
    )
  }
  let buf = Buffer()
  let mut acc = 0
  let mut nbits = 0
  let mut count = 0
  for c in pixel_text {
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
fn diffuse_error(
  work : Array[Int32],
  width : Int32,
  height : Int32,
  x : Int32,
  y : Int32,
  err : Int32,
  mode : DitherMode,
) -> Unit {
  let add = fn(dx : Int32, dy : Int32, share : Int32) {
    let nx = x + dx
    let ny = y + dy
    guard nx >= 0 && nx < width && ny >= 0 && ny < height else { return }
    let idx = ny * width + nx
    work[idx] = work[idx] + share
  }
  match mode {
    Threshold(_) => ()
    FloydSteinberg => {
      add(1, 0, err * 7 / 16)
      add(-1, 1, err * 3 / 16)
      add(0, 1, err * 5 / 16)
      add(1, 1, err * 1 / 16)
    }
    Atkinson => {
      let share = err / 8
      add(1, 0, share)
      add(2, 0, share)
      add(-1, 1, share)
      add(0, 1, share)
      add(1, 1, share)
      add(0, 2, share)
    }
  }
}

///|
/// Halftone 8-bit grayscale `pixels` (one byte per dot, row-major) into a
/// monochrome bitmap. `mode` selects the halftoning strategy (default Atkinson).
/// Raises `RasterError` unless dimensions are positive and `pixels` holds
/// exactly `width * height` bytes.
pub fn MonoBitmap::from_grayscale(
  width : Int32,
  height : Int32,
  pixels : Bytes,
  mode~ : DitherMode = Atkinson,
) -> MonoBitmap raise RasterError {
  let expected = validate_raster_dimensions(width, height)
  if pixels.length().to_int64() != expected {
    raise RasterError::InvalidBitmap(
      "expected \{expected} grayscale bytes for \{width}x\{height}, got \{pixels.length()}",
    )
  }
  let work : Array[Int32] = Array::make(expected.to_int(), 0)
  for i in 0..<work.length() {
    work[i] = pixels[i].to_int()
  }
  let buf = Buffer()
  let mut acc = 0
  let mut nbits = 0
  for y in 0..<height {
    for x in 0..<width {
      let idx = y * width + x
      let old = work[idx]
      let black = match mode {
        Threshold(cutoff) => old < cutoff.clamp(min=0, max=256)
        _ => old < 128
      }
      if black {
        work[idx] = 0
      } else {
        work[idx] = 255
      }
      match mode {
        Threshold(_) => ()
        _ => diffuse_error(work, width, height, x, y, old - work[idx], mode)
      }
      acc = (acc << 1) | (if black { 1 } else { 0 })
      nbits += 1
      if nbits == 8 {
        buf.write_byte(acc.to_byte())
        acc = 0
        nbits = 0
      }
    }
    if nbits > 0 {
      buf.write_byte((acc << (8 - nbits)).to_byte())
      acc = 0
      nbits = 0
    }
  }
  { width, height, data: buf.to_bytes(), }
}

///|
/// Parse Netpbm Plain PGM (`P2`) ASCII text and halftone it into a monochrome
/// bitmap. Samples are scaled from `0..=maxval` to `0..=255` before dithering
/// with `mode` (default Atkinson). `#` line comments are stripped.
pub fn MonoBitmap::from_pgm(
  pgm_text : String,
  mode~ : DitherMode = Atkinson,
) -> MonoBitmap raise RasterError {
  if pgm_text.length() > MAX_NETPBM_TEXT_UNITS {
    raise RasterError::InvalidBitmap("PGM input exceeds size budget")
  }
  let tokens = pbm_tokenize(pgm_text)
  if tokens.length() < 4 || tokens[0] != "P2" {
    raise RasterError::InvalidBitmap("missing P2 magic header")
  }
  guard parse_decimal_digits(tokens[1]) is Some(width) && width > 0 else {
    raise RasterError::InvalidBitmap("invalid PGM width: \{tokens[1]}")
  }
  guard parse_decimal_digits(tokens[2]) is Some(height) && height > 0 else {
    raise RasterError::InvalidBitmap("invalid PGM height: \{tokens[2]}")
  }
  guard parse_decimal_digits(tokens[3]) is Some(maxval) &&
    maxval >= 1 &&
    maxval <= 65535 else {
    raise RasterError::InvalidBitmap("invalid PGM maxval: \{tokens[3]}")
  }
  let pixels = validate_raster_dimensions(width, height)
  if (tokens.length() - 4).to_int64() != pixels {
    raise RasterError::InvalidBitmap(
      "expected \{pixels} PGM samples, got \{tokens.length() - 4}",
    )
  }
  let buf = Buffer()
  for i in 0..<pixels.to_int() {
    let token = tokens[i + 4]
    guard parse_decimal_digits(token) is Some(sample) && sample <= maxval else {
      raise RasterError::InvalidBitmap("invalid PGM sample: \{token}")
    }
    let scaled = ((sample.to_int64() * 255L + (maxval / 2).to_int64()) /
    maxval.to_int64()).to_int()
    buf.write_byte(scaled.to_byte())
  }
  MonoBitmap::from_grayscale(width, height, buf.to_bytes(), mode~)
}

///|
/// Serialize a bitmap to Netpbm Plain PBM (`P1`) ASCII text: a `P1` header,
/// the width and height, then one row of contiguous `1`/`0` digits per line.
/// `MonoBitmap::from_pbm(bmp.to_pbm())` reconstructs `bmp`.
pub fn MonoBitmap::to_pbm(self : MonoBitmap) -> String {
  let sb = StringBuilder()
  sb.write_string("P1\n\{self.width} \{self.height}\n")
  for y in 0..<self.height {
    for x in 0..<self.width {
      sb.write_char(if self.get_pixel(x, y) { '1' } else { '0' })
    }
    sb.write_char('\n')
  }
  sb.to_string()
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
