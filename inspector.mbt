///|
/// Semantic event recovered from an ESC/POS byte stream by the disassembler.
#derive(Eq, Debug)
pub(all) enum DecodedEvent {
  EvInit
  EvAlign(Align)
  EvBold(Bool)
  EvUnderline(UnderlineMode)
  EvInvert(Bool)
  EvScale(Int32, Int32)
  EvFeed(Int32)
  EvCut(CutMode)
  EvBarcodeHeight(Int32)
  EvBarcode(BarcodeSystem, String)
  EvQrModel(Int32)
  EvQrSize(Int32)
  EvQrEc(QrEcLevel)
  EvQrStore(String)
  EvQrPrint
  EvTextLine(String)
  EvPulseDrawer(DrawerPin, Int32, Int32) // (pin, on_ms, off_ms)
  EvBeep(Int32, Int32) // (count, duration_unit)
  EvRasterImage(RasterMode, Int32, Int32, Bytes) // (mode, width_bytes, height, raw)
  EvCodePage(Int32)
  EvChineseMode(Bool)
  EvUnknown(Array[Int32])
}

///|
fn decode_unknown(data : Bytes, start : Int32, end_ : Int32) -> DecodedEvent {
  let bytes : Array[Int32] = []
  for i in start..<end_ {
    bytes.push(data[i].to_int())
  }
  EvUnknown(bytes)
}

///|
fn barcode_system_of(m : Int32) -> BarcodeSystem? {
  match m {
    65 => Some(UpcA)
    67 => Some(Ean13)
    68 => Some(Ean8)
    69 => Some(Code39)
    70 => Some(Itf)
    73 => Some(Code128)
    _ => None
  }
}

///|
/// Decode a GS ( k QR subcommand starting at `i` (data[i] == 0x1D).
/// Returns the event and the index just past the consumed sequence.
fn decode_qr_command(data : Bytes, i : Int32) -> (DecodedEvent, Int32) {
  let n = data.length()
  if n - i < 5 {
    return (decode_unknown(data, i, n), n)
  }
  let total = data[i + 3].to_int() | (data[i + 4].to_int() << 8)
  if total > n - i - 5 {
    return (decode_unknown(data, i, n), n)
  }
  let end_ = i + 5 + total
  if total < 3 || data[i + 5] != b'\x31' {
    return (decode_unknown(data, i, end_), end_)
  }
  let fn_byte = data[i + 6].to_int()
  let arg = data[i + 7].to_int()
  let event = match fn_byte {
    0x41 if total == 4 && (arg == 49 || arg == 50) && data[i + 8] == b'\x00' =>
      EvQrModel(arg - 48)
    0x43 if total == 3 && arg >= 1 && arg <= 16 => EvQrSize(arg)
    0x45 if total == 3 =>
      match arg {
        0x30 => EvQrEc(L)
        0x31 => EvQrEc(M)
        0x32 => EvQrEc(Q)
        0x33 => EvQrEc(H)
        _ => decode_unknown(data, i, end_)
      }
    0x50 if total >= 4 && total <= MAX_QR_BYTES + 3 && arg == 0x30 =>
      EvQrStore(@utf8.decode_lossy(data[i + 8:end_]))
    0x51 if total == 3 && arg == 0x30 => EvQrPrint
    _ => decode_unknown(data, i, end_)
  }
  (event, end_)
}

///|
fn raster_mode_of(m : Int32) -> RasterMode? {
  match m {
    0 | 48 => Some(Normal)
    1 | 49 => Some(DoubleWidth)
    2 | 50 => Some(DoubleHeight)
    3 | 51 => Some(Quadruple)
    _ => None
  }
}

///|
/// Decode a GS v 0 raster image starting at `i` (data[i] == 0x1D).
/// Returns the event and the index just past the consumed sequence.
fn decode_raster_image(data : Bytes, i : Int32) -> (DecodedEvent, Int32) {
  let n = data.length()
  if n - i < 8 {
    return (decode_unknown(data, i, n), n)
  }
  let wb = data[i + 4].to_int() | (data[i + 5].to_int() << 8)
  let h = data[i + 6].to_int() | (data[i + 7].to_int() << 8)
  // Check against the remaining bytes before multiplying two unsigned words.
  if wb == 0 || h == 0 {
    return (decode_unknown(data, i, i + 8), i + 8)
  }
  if h > (n - i - 8) / wb {
    return (decode_unknown(data, i, n), n)
  }
  let end_ = i + 8 + wb * h
  match raster_mode_of(data[i + 3].to_int()) {
    Some(mode) =>
      (EvRasterImage(mode, wb, h, data[i + 8:end_].to_owned()), end_)
    _ => (decode_unknown(data, i, end_), end_)
  }
}

///|
/// Decode one command at i, returning the first byte after its frame.
/// Known but truncated commands consume the remainder, unknown opcodes only
/// consume the two-byte prefix so the following command can still be read.
fn decode_command(data : Bytes, i : Int32) -> (DecodedEvent, Int32) {
  let n = data.length()
  let unknown = (length : Int32) => {
    let end_ = i + length.min(n - i)
    (decode_unknown(data, i, end_), end_)
  }
  match data[i:] {
    [0x1B, 0x40, ..] => (EvInit, i + 2)
    [0x1B, 0x70, pin, on, off, ..] => {
      let pin = match pin {
        0 | 48 => Pin2
        1 | 49 => Pin5
        _ => return unknown(5)
      }
      (EvPulseDrawer(pin, on.to_int() * 2, off.to_int() * 2), i + 5)
    }
    [0x1B, 0x42, count, dur, ..] =>
      (EvBeep(count.to_int(), dur.to_int()), i + 4)
    [0x1B, 0x61, arg, ..] => {
      let align = match arg {
        0 | 48 => Left
        1 | 49 => Center
        2 | 50 => Right
        _ => return unknown(3)
      }
      (EvAlign(align), i + 3)
    }
    [0x1B, 0x2D, arg, ..] => {
      let mode = match arg {
        0 | 48 => NoUnderline
        1 | 49 => Single
        2 | 50 => Double
        _ => return unknown(3)
      }
      (EvUnderline(mode), i + 3)
    }
    [0x1B, 0x45, arg, ..] => (EvBold((arg.to_int() & 1) != 0), i + 3)
    [0x1B, 0x64, arg, ..] => (EvFeed(arg.to_int()), i + 3)
    [0x1B, 0x74, page, ..] => (EvCodePage(page.to_int()), i + 3)
    [0x1C, 0x26, ..] => (EvChineseMode(true), i + 2)
    [0x1C, 0x2E, ..] => (EvChineseMode(false), i + 2)
    [0x1D, 0x76, 0x30, ..] => decode_raster_image(data, i)
    [0x1D, 0x28, 0x6B, ..] => decode_qr_command(data, i)
    [0x1D, 0x6B, m, len, .. payload] => {
      let length = len.to_int()
      guard m.to_int() >= 65 && length <= payload.length() else {
        return unknown(n - i)
      }
      guard length > 0 && barcode_system_of(m.to_int()) is Some(sys) else {
        return unknown(4 + length)
      }
      // Validate the wire data without adding a default CODE128 prefix.
      let raw = @utf8.decode(payload[:length]) catch {
        _ => return unknown(4 + length)
      }
      validate_barcode_payload(sys, raw) catch {
        _ => return unknown(4 + length)
      }
      (EvBarcode(sys, raw), i + 4 + length)
    }
    [0x1D, 0x42, arg, ..] => (EvInvert((arg.to_int() & 1) != 0), i + 3)
    [0x1D, 0x21, arg, ..] => {
      let scale = arg.to_int()
      (EvScale((scale >> 4) + 1, (scale & 0xF) + 1), i + 3)
    }
    [0x1D, 0x56, mode, ..] =>
      match mode {
        0 | 48 => (EvCut(Full), i + 3)
        1 | 49 => (EvCut(Partial), i + 3)
        65 | 103 if n - i >= 4 => (EvCut(Full), i + 4)
        66 | 104 if n - i >= 4 => (EvCut(Partial), i + 4)
        // Function C consumes a feed distance without cutting.
        97 | 98 => unknown(4)
        _ => unknown(3)
      }
    [0x1D, 0x68, arg, ..] => (EvBarcodeHeight(arg.to_int()), i + 3)
    [0x1B, 0x70, ..] | [0x1B, 0x42, ..] | [0x1D, 0x6B, ..] => unknown(n - i)
    _ => unknown(2)
  }
}

///|
/// Disassemble an ESC/POS byte stream into semantic events.
/// Malformed or truncated sequences become EvUnknown without panicking.
pub fn inspect_escpos(data : Bytes) -> Array[DecodedEvent] {
  let events : Array[DecodedEvent] = []
  let n = data.length()
  let mut i = 0
  while i < n {
    if data[i] == b'\x1B' || data[i] == b'\x1C' || data[i] == b'\x1D' {
      let (event, next) = decode_command(data, i)
      events.push(event)
      i = next
      continue
    }
    let start = i
    while i < n &&
          data[i] != b'\x0A' &&
          data[i] != b'\x1B' &&
          data[i] != b'\x1C' &&
          data[i] != b'\x1D' {
      i += 1
    }
    events.push(EvTextLine(@utf8.decode_lossy(data[start:i])))
    if i < n && data[i] == b'\x0A' {
      i += 1
    }
  }
  events
}

///|
/// Human-readable multi-line disassembly log, one event per line.
pub fn disassemble_escpos(data : Bytes) -> String {
  let sb = StringBuilder()
  for event in inspect_escpos(data) {
    match event {
      EvInit => sb.write_string("INIT")
      EvAlign(a) => sb.write_string("ALIGN \{a}")
      EvBold(on) => sb.write_string("BOLD \{on}")
      EvUnderline(mode) => sb.write_string("UNDERLINE \{mode}")
      EvInvert(on) => sb.write_string("INVERT \{on}")
      EvScale(w, h) => sb.write_string("SCALE \{w}x\{h}")
      EvFeed(lines) => sb.write_string("FEED \{lines}")
      EvCut(mode) => sb.write_string("CUT \{mode}")
      EvBarcodeHeight(h) => sb.write_string("BARCODE_HEIGHT \{h}")
      EvBarcode(sys, payload) =>
        sb.write_string("BARCODE \{sys} \{Json::string(payload).stringify()}")
      EvQrModel(model) => sb.write_string("QR_MODEL \{model}")
      EvQrSize(size) => sb.write_string("QR_SIZE \{size}")
      EvQrEc(level) => sb.write_string("QR_EC \{level}")
      EvQrStore(payload) =>
        sb.write_string("QR_STORE \{Json::string(payload).stringify()}")
      EvQrPrint => sb.write_string("QR_PRINT")
      EvTextLine(line) =>
        sb.write_string("TEXT \{Json::string(line).stringify()}")
      EvPulseDrawer(pin, on_ms, off_ms) =>
        sb.write_string("PULSE_DRAWER \{pin} on=\{on_ms}ms off=\{off_ms}ms")
      EvBeep(count, dur) =>
        sb.write_string("BEEP count=\{count} duration=\{dur}")
      EvRasterImage(mode, wb, h, raw) =>
        sb.write_string("RASTER \{mode} \{wb * 8}x\{h} (\{raw.length()} bytes)")
      EvCodePage(page) => sb.write_string("CODE_PAGE \{page}")
      EvChineseMode(on) => sb.write_string("CHINESE_MODE \{on}")
      EvUnknown(bytes) => {
        let buf = Buffer()
        for v in bytes {
          buf.write_byte(v.to_byte())
        }
        sb.write_string("UNKNOWN [\{bytes_to_hex(buf.to_bytes())}]")
      }
    }
    sb.write_char('\n')
  }
  sb.to_string()
}
