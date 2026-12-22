///|
fn patch_byte(bytes : Bytes, offset : Int32, value : Int32) -> Bytes {
  Bytes::makei(bytes.length(), i => {
    if i == offset {
      value.to_byte()
    } else {
      bytes[i]
    }
  })
}

///|
fn patch_u16_le(bytes : Bytes, offset : Int32, value : Int32) -> Bytes {
  Bytes::makei(bytes.length(), i => {
    if i == offset {
      (value & 0xFF).to_byte()
    } else if i == offset + 1 {
      ((value >> 8) & 0xFF).to_byte()
    } else {
      bytes[i]
    }
  })
}

///|
fn full_spectrum_fixture() -> Bytes raise EscposEncodeError {
  let logo = MonoBitmap::from_ascii_art(
    ["#..#", ".##.", ".##.", "#..#"],
    scale=2,
  )
  ReceiptBuilder::new(Mm58)
  .code_page(16)
  .chinese_mode(true)
  .center()
  .bold(true)
  .underline(Double)
  .invert(true)
  .scale(2, 2)
  .text_line("月光服饰")
  .reset_style()
  .divider('-')
  .kv_line("单号", "POS-001")
  .row3("加绒卫衣 (黑/XL)", "x2", "598.00")
  .row4("羊毛围巾", "129.00", "x1", "129.00")
  .raster_image(logo, mode=DoubleWidth)
  .barcode(Ean13, "6901234567892", height=64)
  .barcode(Ean8, "9638507", height=48)
  .barcode(UpcA, "03600029145", height=52)
  .barcode(Itf, "12345670", height=56)
  .barcode(Code39, "MOON-01", height=60)
  .barcode(Code128, "POS-{2026}", height=64)
  .qrcode("https://example.com/退换/POS-001", module_size=6, ec=Q)
  .chinese_mode(false)
  .feed(3)
  .cut(Partial)
  .pulse_drawer(pin=Pin2, on_ms=100, off_ms=200)
  .beep(count=2, duration_unit=3)
  .build()
  .encode_escpos_checked()
}

///|
test "all strict prefixes of a full-spectrum ESC/POS stream inspect and disassemble safely" {
  let full = full_spectrum_fixture()
  assert_true(full.length() > 250)
  for event in inspect_escpos(full) {
    assert_false(event is EvUnknown(_))
  }
  for n in 0..<full.length() {
    let prefix = Bytes::makei(n, i => full[i])
    let events = inspect_escpos(prefix)
    let log = disassemble_escpos(prefix)
    if n == 0 {
      assert_eq(events.length(), 0)
      assert_eq(log, "")
    } else {
      assert_true(events.length() > 0)
      assert_true(events.length() <= n)
      assert_true(log.has_suffix("\n"))
    }
  }
}

///|
test "hostile length-prefixed frames and invalid UTF-8 bytes never panic or desynchronize bounds" {
  // GS ( k QR store with declared length exceeding stream, zero length, and invalid UTF-8 payload.
  let qr_store = b"\x1D\x28\x6B\x07\x00\x31\x50\x30ABCD\x1B\x40"
  assert_eq(inspect_escpos(qr_store), [EvQrStore("ABCD"), EvInit])
  assert_eq(inspect_escpos(patch_u16_le(qr_store, 3, 0xFFFF)), [
    decode_unknown(patch_u16_le(qr_store, 3, 0xFFFF), 0, qr_store.length()),
  ])
  assert_eq(inspect_escpos(patch_u16_le(qr_store, 3, 0)), [
    EvUnknown([0x1D, 0x28, 0x6B, 0x00, 0x00]),
    EvTextLine("1P0ABCD"),
    EvInit,
  ])
  let bad_utf8_qr = patch_byte(patch_byte(qr_store, 8, 0xFF), 9, 0x80)
  let qr_events = inspect_escpos(bad_utf8_qr)
  assert_eq(qr_events.length(), 2)
  assert_true(qr_events[0] is EvQrStore(_))
  assert_eq(qr_events[1], EvInit)

  // GS v 0 raster frame with extreme 16-bit dimensions (65535 x 65535) and invalid mode byte.
  let raster = b"\x1D\x76\x30\x00\x01\x00\x02\x00\xAA\x55\x1B\x40"
  assert_eq(inspect_escpos(raster), [
    EvRasterImage(Normal, 1, 2, b"\xAA\x55"),
    EvInit,
  ])
  let huge_raster = patch_u16_le(patch_u16_le(raster, 4, 0xFFFF), 6, 0xFFFF)
  assert_eq(inspect_escpos(huge_raster), [
    decode_unknown(huge_raster, 0, huge_raster.length()),
  ])
  let bad_mode_raster = patch_byte(raster, 3, 0x7F)
  assert_eq(inspect_escpos(bad_mode_raster), [
    decode_unknown(bad_mode_raster, 0, 10),
    EvInit,
  ])

  // GS k barcode with zero length, 255 length overflow, and invalid UTF-8 payload bytes.
  let barcode = b"\x1D\x6B\x45\x04MOON\x1B\x40"
  assert_eq(inspect_escpos(barcode), [EvBarcode(Code39, "MOON"), EvInit])
  assert_eq(inspect_escpos(patch_byte(barcode, 3, 255)), [
    decode_unknown(patch_byte(barcode, 3, 255), 0, barcode.length()),
  ])
  let bad_utf8_text = b"\x1B\x40\xE4\xB8\xFF\x0A\x1D\x56\x01"
  let text_events = inspect_escpos(bad_utf8_text)
  assert_eq(text_events[0], EvInit)
  assert_true(text_events[1] is EvTextLine(_))
  assert_eq(text_events[2], EvCut(Partial))
}

///|
test "control character smuggling is rejected across layout nodes and retail CLI templates" {
  for ctrl in ["\u0010", "\u001B", "\u001C", "\u001D"] {
    for
      op in [
        ReceiptOp::TextLine("ok\{ctrl}p\u0000\u0010\u0010"),
        KvLine("合计\{ctrl}@", "10.00"),
        Row3("卫衣", "x1\{ctrl}V", "99.00"),
        Row4("短袖", "59.00", "x1", "59.00\{ctrl}B"),
      ] {
      let r : Receipt = { paper: Mm58, ops: [Init, op], }
      assert_true((Some(r.encode_escpos_checked()) catch { _ => None }) is None)
      assert_eq(r.encode_escpos(), b"")
    }
    assert_true(
      run_cli_args_result(
        ["--store", "黑客店\{ctrl}p", "--format", "hex"][:],
      )
      is Err(_),
    )
    assert_true(
      run_cli_args_result(
        ["--item", "大衣\{ctrl}@,黑/L,1,199.00", "--format", "hex"][:],
      )
      is Err(_),
    )
  }
}

///|
test "paper width, JSON schema version, operation count, and raster pixel budgets reject hostile amplification" {
  // Programmatic Custom paper width clamps to 16..=512 so Divider never allocates gigabytes.
  assert_eq(PaperWidth::Custom(-100).columns(), 16)
  assert_eq(PaperWidth::Custom(2147483647).columns(), 512)
  let clamped = ReceiptBuilder::new(Custom(2147483647)).divider('-').build()
  assert_eq(clamped.columns(), 512)
  assert_true(clamped.render_text().length() < 2048)

  // CLI and Receipt JSON reject out-of-budget custom column widths and unsupported schema versions.
  for bad_cols in ["0", "15", "513", "99999999"] {
    assert_true(run_cli_args_result(["--paper", bad_cols][:]) is Err(_))
  }
  for
    bad_json in [
      "{\"version\":2,\"paper\":{\"kind\":\"mm58\"},\"ops\":[]}", "{\"version\":\"1\",\"paper\":{\"kind\":\"mm58\"},\"ops\":[]}",
      "{\"version\":null,\"paper\":{\"kind\":\"mm58\"},\"ops\":[]}", "{\"version\":1,\"paper\":{\"kind\":\"custom\",\"columns\":15},\"ops\":[]}",
      "{\"version\":1,\"paper\":{\"kind\":\"custom\",\"columns\":513},\"ops\":[]}",
      "{\"version\":1,\"paper\":{\"kind\":\"custom\",\"columns\":2147483647},\"ops\":[]}",
    ] {
    assert_true(
      (Some(receipt_from_json_string(bad_json)) catch { _ => None }) is None,
    )
  }

  // Receipt JSON operation budget rejects > 10,000 operations.
  let ops : Array[Json] = Array::make(10001, { "op": "init" })
  let over_ops : Json = {
    "version": 1,
    "paper": { "kind": "mm58" },
    "ops": Json::array(ops),
  }
  assert_true((Some(receipt_from_json(over_ops)) catch { _ => None }) is None)

  // Raster bitmap dimension and pixel budgets reject multi-megapixel allocations.
  assert_true(
    (Some(MonoBitmap::from_packed_bytes(4097, 1, Bytes::make(513, b'\x00'))) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(MonoBitmap::from_packed_bytes(1, 16385, Bytes::make(16385, b'\x00'))) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(MonoBitmap::from_grayscale(4096, 1025, b"")) catch { _ => None })
    is None,
  )
  assert_true(
    (Some(MonoBitmap::from_pbm("P1 4096 1025 0")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(MonoBitmap::from_pgm("P2 4096 1025 255 0")) catch { _ => None })
    is None,
  )
}
