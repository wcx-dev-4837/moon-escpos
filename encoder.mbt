///|
/// Encode a string as UTF-8 without a byte order mark.
pub fn encode_utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
/// Uppercase space-separated hex dump of bytes ("1B 40"); empty input yields "".
pub fn bytes_to_hex(data : Bytes) -> String {
  let digits = b"0123456789ABCDEF"
  let sb = StringBuilder()
  for i, b in data {
    if i > 0 {
      sb.write_char(' ')
    }
    let v = b.to_int()
    sb.write_char(digits[v >> 4].to_char())
    sb.write_char(digits[v & 0xF].to_char())
  }
  sb.to_string()
}

///|
fn write_text_line(buf : Buffer, line : String) -> Unit raise EscposEncodeError {
  // Text has no length prefix. DLE, ESC, FS and GS can start printer commands.
  guard !line.contains_any(chars="\u0010\u001B\u001C\u001D") else {
    raise InvalidEscposData("printer control character in text")
  }
  buf.write_string_utf8(line)
  buf.write_byte(b'\x0A')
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
  validate_barcode_payload(system, payload)
  encode_utf8(payload)
}

///|
/// Check the actual GS k bytes. Every supported code set uses ASCII bytes.
fn validate_barcode_payload(
  system : BarcodeSystem,
  data : String,
) -> Unit raise EscposEncodeError {
  guard data.length() <= 255 else {
    raise InvalidEscposData("barcode exceeds 255 bytes including the code set")
  }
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
    Ean8 => {
      guard data.length() == 7 || data.length() == 8 else {
        raise InvalidEscposData("EAN-8 requires 7 or 8 digits")
      }
      for c in data {
        guard c >= '0' && c <= '9' else {
          raise InvalidEscposData("EAN-8 requires 7 or 8 digits")
        }
      }
    }
    UpcA => {
      guard data.length() == 11 || data.length() == 12 else {
        raise InvalidEscposData("UPC-A requires 11 or 12 digits")
      }
      for c in data {
        guard c >= '0' && c <= '9' else {
          raise InvalidEscposData("UPC-A requires 11 or 12 digits")
        }
      }
    }
    Itf => {
      guard data.length() >= 2 && data.length() % 2 == 0 else {
        raise InvalidEscposData("ITF requires an even number of digits")
      }
      for c in data {
        guard c >= '0' && c <= '9' else {
          raise InvalidEscposData("ITF requires digits 0-9")
        }
      }
    }
    Code39 => {
      guard code39_body(data) is Some(_) else {
        raise InvalidEscposData("invalid CODE39 data or misplaced '*'")
      }
    }
    Code128 => {
      guard code128_symbols(data) is Some(_) else {
        raise InvalidEscposData(
          "invalid CODE128 data for the selected code set",
        )
      }
    }
  }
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
fn beep_parameters(count : Int32, duration : Int32) -> (Int32, Int32) {
  (count.clamp(min=1, max=9), duration.clamp(min=1, max=9))
}

///|
/// Each ESC p timing byte counts two-millisecond intervals.
fn drawer_ticks(ms : Int32) -> Int32 {
  (ms / 2).clamp(min=1, max=255)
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
        buf.write_bytesview(encode_init_sequence())
      }
      SetAlign(a) => {
        buf.write_bytesview(b"\x1B\x61")
        buf.write_byte(
          match a {
            Left => b'\x00'
            Center => b'\x01'
            Right => b'\x02'
          },
        )
      }
      SetBold(on) => {
        buf.write_bytesview(b"\x1B\x45")
        buf.write_byte(if on { b'\x01' } else { b'\x00' })
      }
      SetUnderline(mode) => {
        buf.write_bytesview(b"\x1B\x2D")
        buf.write_byte(
          match mode {
            NoUnderline => b'\x00'
            Single => b'\x01'
            Double => b'\x02'
          },
        )
      }
      SetInvert(on) => {
        buf.write_bytesview(b"\x1D\x42")
        buf.write_byte(if on { b'\x01' } else { b'\x00' })
      }
      SetScale(w, h) => {
        let cw = w.clamp(min=1, max=8)
        let ch = h.clamp(min=1, max=8)
        effective_cols = cols / cw
        buf.write_bytesview(b"\x1D\x21")
        buf.write_byte((((cw - 1) << 4) | (ch - 1)).to_byte())
      }
      ResetStyle => {
        effective_cols = cols
        buf.write_bytesview(
          b"\x1B\x61\x00\x1B\x45\x00\x1B\x2D\x00\x1D\x42\x00\x1D\x21\x00",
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
        let height = h.clamp(min=1, max=255)
        buf.write_bytesview(b"\x1D\x68")
        buf.write_byte(height.to_byte())
        let m = match sys {
          UpcA => 65
          Ean13 => 67
          Ean8 => 68
          Code39 => 69
          Itf => 70
          Code128 => 73
        }
        buf.write_bytesview(b"\x1D\x6B")
        buf.write_byte(m.to_byte())
        buf.write_byte(payload_bytes.length().to_byte())
        buf.write_bytesview(payload_bytes)
      }
      QrCode(data, size, ec) => {
        let payload_bytes = encode_utf8(data)
        guard payload_bytes.length() > 0 &&
          payload_bytes.length() <= MAX_QR_BYTES else {
          raise InvalidEscposData(
            "QR data must be 1 to \{MAX_QR_BYTES} UTF-8 bytes",
          )
        }
        let s = size.clamp(min=1, max=8)
        // Fn 165: select QR model 2
        buf.write_bytesview(b"\x1D\x28\x6B\x04\x00\x31\x41\x32\x00")
        // Fn 167: module size
        buf.write_bytesview(b"\x1D\x28\x6B\x03\x00\x31\x43")
        buf.write_byte(s.to_byte())
        // Fn 169: error correction level
        buf.write_bytesview(b"\x1D\x28\x6B\x03\x00\x31\x45")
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
        buf.write_bytesview(b"\x1D\x28\x6B")
        buf.write_uint16_le(total.to_uint16())
        buf.write_bytesview(b"\x31\x50\x30")
        buf.write_bytesview(payload_bytes)
        // Fn 181: print stored symbol
        buf.write_bytesview(b"\x1D\x28\x6B\x03\x00\x31\x51\x30")
      }
      Feed(n) =>
        if n > 0 {
          buf.write_bytesview(b"\x1B\x64")
          buf.write_byte(n.clamp(min=1, max=255).to_byte())
        }
      Cut(mode) => {
        buf.write_bytesview(b"\x1D\x56")
        buf.write_byte(
          match mode {
            Full => b'\x00'
            Partial => b'\x01'
          },
        )
      }
      PulseDrawer(pin, on_ms, off_ms) => {
        buf.write_bytesview(b"\x1B\x70")
        buf.write_byte(
          match pin {
            Pin2 => b'\x00'
            Pin5 => b'\x01'
          },
        )
        buf.write_byte(drawer_ticks(on_ms).to_byte())
        buf.write_byte(drawer_ticks(off_ms).to_byte())
      }
      Beep(count, dur) => {
        buf.write_bytesview(b"\x1B\x42")
        let (times, unit) = beep_parameters(count, dur)
        buf.write_byte(times.to_byte())
        buf.write_byte(unit.to_byte())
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
        buf.write_bytesview(b"\x1D\x76\x30")
        buf.write_byte(m.to_byte())
        buf.write_uint16_le(x.to_uint16())
        buf.write_uint16_le(y.to_uint16())
        // GS v 0 carries a byte width. Only the high bits of the last byte
        // belong to the image when its pixel width is not byte aligned.
        let used = bmp.width % 8
        if used == 0 {
          buf.write_bytesview(bmp.data)
        } else {
          let mask = 0xFF << (8 - used)
          for row in 0..<y {
            let last = (row + 1) * x - 1
            buf.write_bytesview(bmp.data[row * x:last])
            buf.write_byte((bmp.data[last].to_int() & mask).to_byte())
          }
        }
      }
      SelectCodePage(page) => {
        guard page >= 0 && page <= 255 else {
          raise InvalidEscposData("code page must be between 0 and 255")
        }
        buf.write_bytesview(b"\x1B\x74")
        buf.write_byte(page.to_byte())
      }
      SetChineseMode(on) =>
        buf.write_bytesview(if on { b"\x1C\x26" } else { b"\x1C\x2E" })
    }
  }
  buf.to_bytes()
}

///|
/// Compile this receipt, returning empty bytes on encoding failure.
pub fn Receipt::encode_escpos(self : Receipt) -> Bytes {
  encode_escpos(self)
}
