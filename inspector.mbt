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
    67 => Some(Ean13)
    69 => Some(Code39)
    73 => Some(Code128)
    _ => None
  }
}

///|
/// Decode a GS ( k QR subcommand starting at `i` (data[i] == 0x1D).
/// Returns the event and the index just past the consumed sequence.
fn decode_qr_command(data : Bytes, i : Int32) -> (DecodedEvent, Int32) {
  let n = data.length()
  if i + 7 >= n {
    return (decode_unknown(data, i, n), n)
  }
  let total = data[i + 3].to_int() | (data[i + 4].to_int() << 8)
  let end_ = i + 5 + total
  if total < 2 || end_ > n {
    return (decode_unknown(data, i, n), n)
  }
  let fn_byte = data[i + 6].to_int()
  let event = match fn_byte {
    0x41 =>
      if total == 4 {
        EvQrModel(data[i + 7].to_int() - 48)
      } else {
        decode_unknown(data, i, end_)
      }
    0x43 =>
      if total == 3 {
        EvQrSize(data[i + 7].to_int())
      } else {
        decode_unknown(data, i, end_)
      }
    0x45 =>
      if total == 3 {
        EvQrEc(
          match data[i + 7].to_int() {
            0x30 => L
            0x31 => M
            0x32 => Q
            _ => H
          },
        )
      } else {
        decode_unknown(data, i, end_)
      }
    0x50 =>
      if total >= 3 && data[i + 7] == b'\x30' {
        EvQrStore(@utf8.decode_lossy(data[i + 8:end_]))
      } else {
        decode_unknown(data, i, end_)
      }
    0x51 => if total == 3 { EvQrPrint } else { decode_unknown(data, i, end_) }
    _ => decode_unknown(data, i, end_)
  }
  (event, end_)
}

///|
fn raster_mode_of(m : Int32) -> RasterMode? {
  match m {
    0 => Some(Normal)
    1 => Some(DoubleWidth)
    2 => Some(DoubleHeight)
    3 => Some(Quadruple)
    _ => None
  }
}

///|
/// Decode a GS v 0 raster image starting at `i` (data[i] == 0x1D).
/// Returns the event and the index just past the consumed sequence.
fn decode_raster_image(data : Bytes, i : Int32) -> (DecodedEvent, Int32) {
  let n = data.length()
  if i + 8 > n {
    return (decode_unknown(data, i, n), n)
  }
  let wb = data[i + 4].to_int() | (data[i + 5].to_int() << 8)
  let h = data[i + 6].to_int() | (data[i + 7].to_int() << 8)
  let end_ = i + 8 + wb * h
  match raster_mode_of(data[i + 3].to_int()) {
    Some(mode) if wb > 0 && h > 0 && end_ <= n =>
      (EvRasterImage(mode, wb, h, data[i + 8:end_].to_owned()), end_)
    _ => (decode_unknown(data, i, n), n)
  }
}

///|
/// Disassemble an ESC/POS byte stream into semantic events.
/// Malformed or truncated sequences become `EvUnknown` without panicking.
pub fn inspect_escpos(data : Bytes) -> Array[DecodedEvent] {
  let events : Array[DecodedEvent] = []
  let n = data.length()
  let mut i = 0
  while i < n {
    let b = data[i]
    if b == b'\x1B' {
      if i + 1 >= n {
        events.push(decode_unknown(data, i, n))
        i = n
        continue
      }
      let cmd = data[i + 1]
      if cmd == b'\x40' {
        events.push(EvInit)
        i += 2
        continue
      }
      if cmd == b'\x70' {
        if i + 5 > n {
          events.push(decode_unknown(data, i, n))
          i = n
          continue
        }
        let pin = if data[i + 2].to_int() == 1 { Pin5 } else { Pin2 }
        events.push(
          EvPulseDrawer(pin, data[i + 3].to_int() * 2, data[i + 4].to_int() * 2),
        )
        i += 5
        continue
      }
      if cmd == b'\x42' {
        if i + 4 > n {
          events.push(decode_unknown(data, i, n))
          i = n
          continue
        }
        events.push(EvBeep(data[i + 2].to_int(), data[i + 3].to_int()))
        i += 4
        continue
      }
      if i + 2 >= n {
        events.push(decode_unknown(data, i, n))
        i = n
        continue
      }
      let arg = data[i + 2].to_int()
      match cmd {
        b'\x61' =>
          events.push(
            EvAlign(
              match arg {
                0 => Left
                1 => Center
                _ => Right
              },
            ),
          )
        b'\x45' => events.push(EvBold(arg != 0))
        b'\x2D' =>
          events.push(
            EvUnderline(
              match arg {
                0 => NoUnderline
                1 => Single
                _ => Double
              },
            ),
          )
        b'\x64' => events.push(EvFeed(arg))
        _ => {
          events.push(decode_unknown(data, i, i + 2))
          i += 2
          continue
        }
      }
      i += 3
      continue
    }
    if b == b'\x1D' {
      if i + 1 >= n {
        events.push(decode_unknown(data, i, n))
        i = n
        continue
      }
      let cmd = data[i + 1]
      if cmd == b'\x76' {
        if i + 2 < n && data[i + 2] == b'\x30' {
          let (event, next) = decode_raster_image(data, i)
          events.push(event)
          i = next
        } else {
          events.push(decode_unknown(data, i, i + 2))
          i += 2
        }
        continue
      }
      if cmd == b'\x28' {
        if i + 2 < n && data[i + 2] == b'\x6B' {
          let (event, next) = decode_qr_command(data, i)
          events.push(event)
          i = next
        } else {
          events.push(decode_unknown(data, i, i + 2))
          i += 2
        }
        continue
      }
      if cmd == b'\x6B' {
        if i + 3 >= n {
          events.push(decode_unknown(data, i, n))
          i = n
          continue
        }
        let m = data[i + 2].to_int()
        let len = data[i + 3].to_int()
        let payload_end = i + 4 + len
        match barcode_system_of(m) {
          Some(sys) if payload_end <= n => {
            events.push(
              EvBarcode(sys, @utf8.decode_lossy(data[i + 4:payload_end])),
            )
            i = payload_end
          }
          _ => {
            events.push(decode_unknown(data, i, n))
            i = n
          }
        }
        continue
      }
      if i + 2 >= n {
        events.push(decode_unknown(data, i, n))
        i = n
        continue
      }
      let arg = data[i + 2].to_int()
      match cmd {
        b'\x42' => events.push(EvInvert(arg != 0))
        b'\x21' => events.push(EvScale(((arg >> 4) & 0xF) + 1, (arg & 0xF) + 1))
        b'\x56' => events.push(EvCut(if arg == 0 { Full } else { Partial }))
        b'\x68' => events.push(EvBarcodeHeight(arg))
        _ => {
          events.push(decode_unknown(data, i, i + 2))
          i += 2
          continue
        }
      }
      i += 3
      continue
    }
    // Text run: consume up to LF, stopping before any embedded escape prefix.
    let start = i
    let mut j = i
    while j < n &&
          data[j] != b'\x0A' &&
          data[j] != b'\x1B' &&
          data[j] != b'\x1D' {
      j += 1
    }
    if j > start {
      events.push(EvTextLine(@utf8.decode_lossy(data[start:j])))
      i = j
    }
    if i < n && data[i] == b'\x0A' {
      if j == start {
        events.push(EvTextLine(""))
      }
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
        sb.write_string("BARCODE \{sys} \"\{payload}\"")
      EvQrModel(model) => sb.write_string("QR_MODEL \{model}")
      EvQrSize(size) => sb.write_string("QR_SIZE \{size}")
      EvQrEc(level) => sb.write_string("QR_EC \{level}")
      EvQrStore(payload) => sb.write_string("QR_STORE \"\{payload}\"")
      EvQrPrint => sb.write_string("QR_PRINT")
      EvTextLine(line) => sb.write_string("TEXT \"\{line}\"")
      EvPulseDrawer(pin, on_ms, off_ms) =>
        sb.write_string("PULSE_DRAWER \{pin} on=\{on_ms}ms off=\{off_ms}ms")
      EvBeep(count, dur) =>
        sb.write_string("BEEP count=\{count} duration=\{dur}")
      EvRasterImage(mode, wb, h, raw) =>
        sb.write_string("RASTER \{mode} \{wb * 8}x\{h} (\{raw.length()} bytes)")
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
