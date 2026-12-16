///|
fn clamp_int(v : Int32, lo : Int32, hi : Int32) -> Int32 {
  if v < lo {
    lo
  } else if v > hi {
    hi
  } else {
    v
  }
}

///|
/// Pure UTF-8 encoding of a string's Unicode scalar values (1..4 bytes each).
pub fn encode_utf8(s : String) -> Bytes {
  let buf = Buffer()
  for c in s {
    let cp = c.to_int()
    if cp <= 0x7F {
      buf.write_byte(cp.to_byte())
    } else if cp <= 0x7FF {
      buf.write_byte((0xC0 | (cp >> 6)).to_byte())
      buf.write_byte((0x80 | (cp & 0x3F)).to_byte())
    } else if cp <= 0xFFFF {
      buf.write_byte((0xE0 | (cp >> 12)).to_byte())
      buf.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      buf.write_byte((0x80 | (cp & 0x3F)).to_byte())
    } else {
      buf.write_byte((0xF0 | (cp >> 18)).to_byte())
      buf.write_byte((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      buf.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      buf.write_byte((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  buf.to_bytes()
}

///|
fn hex_digit(nibble : Int32) -> Char {
  match nibble & 0xF {
    0 => '0'
    1 => '1'
    2 => '2'
    3 => '3'
    4 => '4'
    5 => '5'
    6 => '6'
    7 => '7'
    8 => '8'
    9 => '9'
    10 => 'A'
    11 => 'B'
    12 => 'C'
    13 => 'D'
    14 => 'E'
    _ => 'F'
  }
}

///|
/// Uppercase space-separated hex dump of bytes ("1B 40"); empty input yields "".
pub fn bytes_to_hex(data : Bytes) -> String {
  let sb = StringBuilder()
  for i, b in data {
    if i > 0 {
      sb.write_char(' ')
    }
    let v = b.to_int()
    sb.write_char(hex_digit(v >> 4))
    sb.write_char(hex_digit(v))
  }
  sb.to_string()
}

///|
fn write_text_line(buf : Buffer, line : String) -> Unit {
  for b in encode_utf8(line) {
    buf.write_byte(b)
  }
  buf.write_byte(b'\x0A')
}

///|
fn write_raw(buf : Buffer, data : Bytes) -> Unit {
  for b in data {
    buf.write_byte(b)
  }
}

///|
/// A field cannot be represented by its ESC/POS command.
#derive(Eq, Debug)
pub(all) suberror EscposEncodeError {
  InvalidEscposData(String)
}

///|
const MAX_QR_BYTES : Int32 = 7089

///|
/// A CODE39 start and stop marker may each be supplied independently.
/// An interior '*' would terminate the symbol before the end of the data.
fn code39_body(data : String) -> Array[Char]? {
  let chars = data.to_array()
  let start = if data.has_prefix("*") { 1 } else { 0 }
  let end_ = chars.length() - (if data.has_suffix("*") { 1 } else { 0 })
  guard start < end_ else { return None }
  let body : Array[Char] = []
  for i in start..<end_ {
    let c = chars[i]
    guard (c >= '0' && c <= '9') ||
      (c >= 'A' && c <= 'Z') ||
      " $%+-./".contains_char(c) else {
      return None
    }
    body.push(c)
  }
  Some(body)
}

///|
fn code128_payload(data : String) -> String {
  if data.has_prefix("{A") || data.has_prefix("{B") || data.has_prefix("{C") {
    data
  } else {
    "{B" + data.replace_all(old="{", new="{{")
  }
}

///|
/// Interpret the actual GS k payload. Set C uses one byte (0..99) per
/// digit pair. Code changes and function symbols also enter the checksum.
fn code128_symbols(payload : String) -> Array[Int32]? {
  let chars = payload.to_array()
  guard chars.length() > 2 && chars[0] == '{' else { return None }
  let mut set = chars[1]
  let start = match set {
    'A' => 103
    'B' => 104
    'C' => 105
    _ => return None
  }
  let symbols = [start]
  let mut shift = false
  let mut i = 2
  while i < chars.length() {
    let mut ch = chars[i]
    i += 1
    if ch == '{' {
      guard i < chars.length() else { return None }
      ch = chars[i]
      i += 1
      if ch != '{' {
        guard !shift else { return None }
        let code = match ch {
          'A' if set != 'A' => 101
          'B' if set != 'B' => 100
          'C' if set != 'C' => 99
          '1' => 102
          '2' if set != 'C' => 97
          '3' if set != 'C' => 96
          '4' if set != 'C' => if set == 'A' { 101 } else { 100 }
          'S' if set != 'C' => 98
          _ => return None
        }
        symbols.push(code)
        if ch == 'S' {
          shift = true
        } else if ch == 'A' || ch == 'B' || ch == 'C' {
          set = ch
        }
        continue
      }
    }
    let active = if shift { if set == 'A' { 'B' } else { 'A' } } else { set }
    shift = false
    let cp = ch.to_int()
    match active {
      'A' if cp <= 95 => symbols.push(if cp < 32 { cp + 64 } else { cp - 32 })
      'B' if cp >= 32 && cp <= 127 => symbols.push(cp - 32)
      'C' if cp <= 99 => symbols.push(cp)
      _ => return None
    }
  }
  if shift {
    None
  } else {
    Some(symbols)
  }
}

///|
fn barcode_payload(
  system : BarcodeSystem,
  data : String,
) -> Bytes raise EscposEncodeError {
  if data.is_empty() {
    raise InvalidEscposData("barcode data must not be empty")
  }
  let payload = if system == Code128 { code128_payload(data) } else { data }
  match system {
    Ean13 => {
      guard data.length() == 12 || data.length() == 13 else {
        raise InvalidEscposData("EAN-13 requires 12 or 13 digits")
      }
      for c in data {
        guard c >= '0' && c <= '9' else {
          raise InvalidEscposData("EAN-13 requires 12 or 13 digits")
        }
      }
    }
    Code39 => {
      guard code39_body(data) is Some(_) else {
        raise InvalidEscposData("invalid CODE39 data or misplaced '*'")
      }
    }
    Code128 => {
      guard code128_symbols(payload) is Some(_) else {
        raise InvalidEscposData(
          "invalid CODE128 data for the selected code set",
        )
      }
    }
  }
  let bytes = encode_utf8(payload)
  guard bytes.length() <= 255 else {
    raise InvalidEscposData("barcode exceeds 255 bytes including the code set")
  }
  bytes
}

///|
/// Return an empty stream if any command cannot be encoded. Use
/// Receipt::encode_escpos_checked to obtain the specific error.
pub fn encode_escpos(receipt : Receipt) -> Bytes {
  receipt.encode_escpos_checked() catch {
    InvalidEscposData(_) => b""
  }
}

///|
/// Compile a complete receipt, rejecting invalid payloads before they can
/// truncate a length field or desynchronize the next command.
pub fn Receipt::encode_escpos_checked(
  self : Receipt,
) -> Bytes raise EscposEncodeError {
  let buf = Buffer()
  let cols = self.columns()
  let mut effective_cols = cols
  for op in self.operations() {
    match op {
      Init => {
        effective_cols = cols
        buf.write_byte(b'\x1B')
        buf.write_byte(b'\x40')
      }
      SetAlign(a) => {
        buf.write_byte(b'\x1B')
        buf.write_byte(b'\x61')
        buf.write_byte(
          match a {
            Left => b'\x00'
            Center => b'\x01'
            Right => b'\x02'
          },
        )
      }
      SetBold(on) => {
        buf.write_byte(b'\x1B')
        buf.write_byte(b'\x45')
        buf.write_byte(if on { b'\x01' } else { b'\x00' })
      }
      SetUnderline(mode) => {
        buf.write_byte(b'\x1B')
        buf.write_byte(b'\x2D')
        buf.write_byte(
          match mode {
            NoUnderline => b'\x00'
            Single => b'\x01'
            Double => b'\x02'
          },
        )
      }
      SetInvert(on) => {
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x42')
        buf.write_byte(if on { b'\x01' } else { b'\x00' })
      }
      SetScale(w, h) => {
        let cw = clamp_int(w, 1, 8)
        let ch = clamp_int(h, 1, 8)
        effective_cols = cols / cw
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x21')
        buf.write_byte((((cw - 1) << 4) | (ch - 1)).to_byte())
      }
      ResetStyle => {
        effective_cols = cols
        write_raw(
          buf, b"\x1B\x61\x00\x1B\x45\x00\x1B\x2D\x00\x1D\x42\x00\x1D\x21\x00",
        )
      }
      TextLine(_)
      | Divider(_)
      | KvLine(_, _)
      | Row3(_, _, _)
      | Row4(_, _, _, _) =>
        for line in op.layout_lines(effective_cols) {
          write_text_line(buf, line)
        }
      Barcode(sys, data, h) => {
        let payload_bytes = barcode_payload(sys, data)
        let height = clamp_int(h, 1, 255)
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x68')
        buf.write_byte(height.to_byte())
        let m = match sys {
          Ean13 => 67
          Code39 => 69
          Code128 => 73
        }
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x6B')
        buf.write_byte(m.to_byte())
        buf.write_byte(payload_bytes.length().to_byte())
        write_raw(buf, payload_bytes)
      }
      QrCode(data, size, ec) => {
        let payload_bytes = encode_utf8(data)
        guard payload_bytes.length() > 0 &&
          payload_bytes.length() <= MAX_QR_BYTES else {
          raise InvalidEscposData(
            "QR data must be 1 to \{MAX_QR_BYTES} UTF-8 bytes",
          )
        }
        let s = clamp_int(size, 1, 8)
        // Fn 165: select QR model 2
        write_raw(buf, b"\x1D\x28\x6B\x04\x00\x31\x41\x32\x00")
        // Fn 167: module size
        write_raw(buf, b"\x1D\x28\x6B\x03\x00\x31\x43")
        buf.write_byte(s.to_byte())
        // Fn 169: error correction level
        write_raw(buf, b"\x1D\x28\x6B\x03\x00\x31\x45")
        buf.write_byte(
          match ec {
            L => b'\x30'
            M => b'\x31'
            Q => b'\x32'
            H => b'\x33'
          },
        )
        // Fn 180: store data (pL pH cover cn/fn/m + payload)
        let total = payload_bytes.length() + 3
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x28')
        buf.write_byte(b'\x6B')
        buf.write_byte((total & 0xFF).to_byte())
        buf.write_byte(((total >> 8) & 0xFF).to_byte())
        write_raw(buf, b"\x31\x50\x30")
        write_raw(buf, payload_bytes)
        // Fn 181: print stored symbol
        write_raw(buf, b"\x1D\x28\x6B\x03\x00\x31\x51\x30")
      }
      Feed(n) =>
        if n > 0 {
          buf.write_byte(b'\x1B')
          buf.write_byte(b'\x64')
          buf.write_byte(clamp_int(n, 1, 255).to_byte())
        }
      Cut(mode) => {
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x56')
        buf.write_byte(
          match mode {
            Full => b'\x00'
            Partial => b'\x01'
          },
        )
      }
      PulseDrawer(pin, on_ms, off_ms) => {
        buf.write_byte(b'\x1B')
        buf.write_byte(b'\x70')
        buf.write_byte(
          match pin {
            Pin2 => b'\x00'
            Pin5 => b'\x01'
          },
        )
        buf.write_byte(clamp_int(on_ms / 2, 1, 255).to_byte())
        buf.write_byte(clamp_int(off_ms / 2, 1, 255).to_byte())
      }
      Beep(count, dur) => {
        buf.write_byte(b'\x1B')
        buf.write_byte(b'\x42')
        buf.write_byte(clamp_int(count, 1, 9).to_byte())
        buf.write_byte(clamp_int(dur, 1, 9).to_byte())
      }
      RasterImage(bmp, mode) => {
        let m = match mode {
          Normal => 0
          DoubleWidth => 1
          DoubleHeight => 2
          Quadruple => 3
        }
        let x = bmp.width_bytes()
        let y = bmp.height
        guard x > 0 &&
          x <= 65535 &&
          y > 0 &&
          y <= 65535 &&
          x.to_int64() * y.to_int64() == bmp.data.length().to_int64() else {
          raise InvalidEscposData(
            "invalid raster dimensions or packed byte count",
          )
        }
        buf.write_byte(b'\x1D')
        buf.write_byte(b'\x76')
        buf.write_byte(b'\x30')
        buf.write_byte(m.to_byte())
        buf.write_byte((x & 0xFF).to_byte())
        buf.write_byte(((x >> 8) & 0xFF).to_byte())
        buf.write_byte((y & 0xFF).to_byte())
        buf.write_byte(((y >> 8) & 0xFF).to_byte())
        write_raw(buf, bmp.data)
      }
    }
  }
  buf.to_bytes()
}

///|
/// Compile this receipt, returning empty bytes on encoding failure.
pub fn Receipt::encode_escpos(self : Receipt) -> Bytes {
  encode_escpos(self)
}
