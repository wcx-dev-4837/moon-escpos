///|
fn ops_events(
  paper : PaperWidth,
  ops : Array[ReceiptOp],
) -> Array[DecodedEvent] {
  let all_ops : Array[ReceiptOp] = [Init]
  for op in ops {
    all_ops.push(op)
  }
  inspect_escpos(encode_escpos({ paper, ops: all_ops, }))
}

///|
test "inspect init" {
  assert_eq(inspect_escpos(b"\x1B\x40"), [EvInit])
  assert_eq(inspect_escpos(b""), [])
}

///|
test "inspect align variants" {
  assert_eq(ops_events(Mm80, [SetAlign(Left)]), [EvInit, EvAlign(Left)])
  assert_eq(ops_events(Mm80, [SetAlign(Center)]), [EvInit, EvAlign(Center)])
  assert_eq(ops_events(Mm80, [SetAlign(Right)]), [EvInit, EvAlign(Right)])
  assert_eq(inspect_escpos(b"\x1B\x61\x09"), [EvUnknown([27, 97, 9])])
}

///|
test "inspect bold on off" {
  assert_eq(ops_events(Mm80, [SetBold(true)]), [EvInit, EvBold(true)])
  assert_eq(ops_events(Mm80, [SetBold(false)]), [EvInit, EvBold(false)])
  // ESC E and GS B use the low bit of n, including ASCII "0" and "1".
  assert_eq(inspect_escpos(b"\x1B\x45\x30"), [EvBold(false)])
  assert_eq(inspect_escpos(b"\x1B\x45\x31"), [EvBold(true)])
}

///|
test "inspect underline modes" {
  assert_eq(ops_events(Mm80, [SetUnderline(NoUnderline)]), [
    EvInit,
    EvUnderline(NoUnderline),
  ])
  assert_eq(ops_events(Mm80, [SetUnderline(Single)]), [
    EvInit,
    EvUnderline(Single),
  ])
  assert_eq(ops_events(Mm80, [SetUnderline(Double)]), [
    EvInit,
    EvUnderline(Double),
  ])
  assert_eq(inspect_escpos(b"\x1B\x2D\x07"), [EvUnknown([27, 45, 7])])
}

///|
test "inspect invert toggle" {
  assert_eq(ops_events(Mm80, [SetInvert(true)]), [EvInit, EvInvert(true)])
  assert_eq(ops_events(Mm80, [SetInvert(false)]), [EvInit, EvInvert(false)])
}

///|
test "inspect scale multipliers" {
  assert_eq(ops_events(Mm80, [SetScale(1, 1)]), [EvInit, EvScale(1, 1)])
  assert_eq(ops_events(Mm80, [SetScale(2, 2)]), [EvInit, EvScale(2, 2)])
  assert_eq(inspect_escpos(b"\x1D\x21\x77"), [EvScale(8, 8)])
}

///|
test "inspect feed lines" {
  assert_eq(ops_events(Mm80, [Feed(3)]), [EvInit, EvFeed(3)])
  assert_eq(inspect_escpos(b"\x1B\x64\xFF"), [EvFeed(255)])
}

///|
test "inspect cut modes" {
  assert_eq(ops_events(Mm80, [Cut(Full)]), [EvInit, EvCut(Full)])
  assert_eq(ops_events(Mm80, [Cut(Partial)]), [EvInit, EvCut(Partial)])
  assert_eq(inspect_escpos(b"\x1D\x56\x42"), [EvUnknown([29, 86, 66])])
  assert_eq(inspect_escpos(b"\x1D\x56\x42\x05\x1D\x56\x41\x00"), [
    EvCut(Partial),
    EvCut(Full),
  ])
}

///|
test "inspect ASCII parameters and low-bit switches" {
  assert_eq(
    inspect_escpos(
      b"\x1B\x61\x30\x1B\x61\x31\x1B\x2D\x30\x1B\x2D\x31\x1D\x56\x30",
    ),
    [
      EvAlign(Left),
      EvAlign(Center),
      EvUnderline(NoUnderline),
      EvUnderline(Single),
      EvCut(Full),
    ],
  )
  assert_eq(inspect_escpos(b"\x1B\x45\x02\x1D\x42\x30\x1D\x42\x03"), [
    EvBold(false),
    EvInvert(false),
    EvInvert(true),
  ])
  assert_eq(
    inspect_escpos(b"\x1B\x70\x31\x01\x02\x1D\x76\x30\x33\x01\x00\x01\x00\x80"),
    [EvPulseDrawer(Pin5, 2, 4), EvRasterImage(Quadruple, 1, 1, b"\x80")],
  )
}

///|
test "invalid length-delimited frames preserve subsequent commands" {
  for
    frame in [
      b"\x1D\x28\x6B\x01\x00\x31", b"\x1D\x28\x6B\x03\x00\x30\x43\x03", b"\x1D\x28\x6B\x03\x00\x31\x45\x34",
      b"\x1D\x28\x6B\x03\x00\x31\x51\x31", b"\x1D\x76\x30\x09\x01\x00\x01\x00\xFF",
      b"\x1D\x6B\x48\x01\x41", b"\x1D\x76\x30\x00\x00\x00\x01\x00", b"\x1D\x56\x61\x0A",
    ] {
    assert_eq(inspect_escpos(frame + b"\x1B\x40"), [
      decode_unknown(frame, 0, frame.length()),
      EvInit,
    ])
  }
}

///|
test "truncated raster size cannot wrap into a negative slice" {
  let frame = b"\x1D\x76\x30\x00\xFF\xFF\xFF\xFF"
  assert_eq(inspect_escpos(frame), [
    EvUnknown([29, 118, 48, 0, 255, 255, 255, 255]),
  ])
}

///|
test "inspect barcode height" {
  assert_eq(inspect_escpos(b"\x1D\x68\x50"), [EvBarcodeHeight(80)])
  assert_eq(inspect_escpos(b"\x1D\x68\xFF"), [EvBarcodeHeight(255)])
}

///|
test "inspect barcode ean13 payload" {
  let events = ops_events(Mm80, [Barcode(Ean13, "6901234567892", 80)])
  assert_eq(events, [
    EvInit,
    EvBarcodeHeight(80),
    EvBarcode(Ean13, "6901234567892"),
  ])
}

///|
test "inspect barcode code39 payload" {
  let events = ops_events(Mm80, [Barcode(Code39, "MOON", 64)])
  assert_eq(events, [EvInit, EvBarcodeHeight(64), EvBarcode(Code39, "MOON")])
}

///|
test "inspect barcode code128 keeps code set prefix" {
  let events = ops_events(Mm80, [Barcode(Code128, "MOON-001", 64)])
  assert_eq(events, [
    EvInit,
    EvBarcodeHeight(64),
    EvBarcode(Code128, "{BMOON-001"),
  ])
}

///|
test "inspect qr model size ec store print" {
  let events = ops_events(Mm80, [QrCode("https://example.com/r/1", 6, M)])
  assert_eq(events, [
    EvInit,
    EvQrModel(2),
    EvQrSize(6),
    EvQrEc(M),
    EvQrStore("https://example.com/r/1"),
    EvQrPrint,
  ])
}

///|
test "inspect qr all ec levels and cjk store" {
  let levels : Array[QrEcLevel] = [QrEcLevel::L, M, Q, H]
  for ec in levels {
    let events = ops_events(Mm80, [QrCode("中文", 3, ec)])
    assert_eq(events[3], EvQrEc(ec))
    assert_eq(events[4], EvQrStore("中文"))
  }
}

///|
test "inspect text lines ascii cjk and empty" {
  assert_eq(
    ops_events(Mm80, [TextLine("Hello"), TextLine(""), TextLine("月光服饰")]),
    [EvInit, EvTextLine("Hello"), EvTextLine(""), EvTextLine("月光服饰")],
  )
}

///|
test "inspect trailing text without final line feed" {
  assert_eq(inspect_escpos(encode_utf8("tail")), [EvTextLine("tail")])
  assert_eq(inspect_escpos(b"\x1B\x40" + encode_utf8("tail")), [
    EvInit,
    EvTextLine("tail"),
  ])
}

///|
test "closed loop chinese apparel receipt roundtrip" {
  let receipt = ReceiptBuilder::new(Mm80)
    .center()
    .bold(true)
    .scale(2, 2)
    .text_line("月光服饰")
    .reset_style()
    .center()
    .text_line("MOON APPAREL")
    .left()
    .divider('-')
    .row3("卫衣", "x1", "299.00")
    .row3("牛仔裤", "x2", "398.00")
    .kv_line("合计", "697.00")
    .barcode(Code128, "MOON-001", height=80)
    .qrcode("https://example.com/r/1", module_size=6, ec=M)
    .feed(3)
    .cut(Partial)
    .build()
  let events = inspect_escpos(receipt.encode_escpos())
  let expected : Array[DecodedEvent] = [
    EvInit,
    EvAlign(Center),
    EvBold(true),
    EvScale(2, 2),
    EvTextLine("月光服饰"),
    EvAlign(Left),
    EvBold(false),
    EvUnderline(NoUnderline),
    EvInvert(false),
    EvScale(1, 1),
    EvAlign(Center),
    EvTextLine("MOON APPAREL"),
    EvAlign(Left),
    EvTextLine(repeat_char('-', 48)),
  ]
  for line in format_row3("卫衣", "x1", "299.00", 48) {
    expected.push(EvTextLine(line))
  }
  for line in format_row3("牛仔裤", "x2", "398.00", 48) {
    expected.push(EvTextLine(line))
  }
  for line in format_kv_line("合计", "697.00", 48) {
    expected.push(EvTextLine(line))
  }
  expected.push(EvBarcodeHeight(80))
  expected.push(EvBarcode(Code128, "{BMOON-001"))
  expected.push(EvQrModel(2))
  expected.push(EvQrSize(6))
  expected.push(EvQrEc(M))
  expected.push(EvQrStore("https://example.com/r/1"))
  expected.push(EvQrPrint)
  expected.push(EvFeed(3))
  expected.push(EvCut(Partial))
  assert_eq(events, expected)
}

///|
test "disassemble readable log lines" {
  let receipt = ReceiptBuilder::new(Mm80)
    .center()
    .text_line("你好")
    .barcode(Code128, "MOON-001", height=80)
    .qrcode("https://example.com/r/1", module_size=6, ec=M)
    .cut(Partial)
    .build()
  let log = disassemble_escpos(receipt.encode_escpos())
  let expected = StringBuilder()
  expected.write_string("INIT\n")
  expected.write_string("ALIGN Center\n")
  expected.write_string("TEXT \"你好\"\n")
  expected.write_string("BARCODE_HEIGHT 80\n")
  expected.write_string("BARCODE Code128 \"{BMOON-001\"\n")
  expected.write_string("QR_MODEL 2\n")
  expected.write_string("QR_SIZE 6\n")
  expected.write_string("QR_EC M\n")
  expected.write_string("QR_STORE \"https://example.com/r/1\"\n")
  expected.write_string("QR_PRINT\n")
  expected.write_string("CUT Partial\n")
  assert_eq(log, expected.to_string())
}

///|
test "disassemble unknown bytes as hex" {
  assert_eq(disassemble_escpos(b"\x1B\x5A"), "UNKNOWN [1B 5A]\n")
  assert_eq(disassemble_escpos(b""), "")
}

///|
test "truncated escape sequences yield unknown without panic" {
  assert_eq(inspect_escpos(b"\x1B"), [EvUnknown([0x1B])])
  assert_eq(inspect_escpos(b"\x1B\x61"), [EvUnknown([0x1B, 0x61])])
  assert_eq(inspect_escpos(b"\x1D"), [EvUnknown([0x1D])])
  assert_eq(inspect_escpos(b"\x1D\x21"), [EvUnknown([0x1D, 0x21])])
  assert_eq(inspect_escpos(b"\x1B\x40\x1B\x45"), [
    EvInit,
    EvUnknown([0x1B, 0x45]),
  ])
}

///|
test "unknown escape opcode consumes prefix only" {
  assert_eq(inspect_escpos(b"\x1B\x5A\x1B\x40"), [
    EvUnknown([0x1B, 0x5A]),
    EvInit,
  ])
  assert_eq(inspect_escpos(b"\x1D\x7A\x1D\x56\x01"), [
    EvUnknown([0x1D, 0x7A]),
    EvCut(Partial),
  ])
}

///|
test "truncated barcode framing yields unknown" {
  // header only
  assert_eq(inspect_escpos(b"\x1D\x6B\x49"), [EvUnknown([0x1D, 0x6B, 0x49])])
  // declared length exceeds remaining payload
  assert_eq(inspect_escpos(b"\x1D\x6B\x49\x05\x41\x42"), [
    EvUnknown([0x1D, 0x6B, 0x49, 0x05, 0x41, 0x42]),
  ])
  // unsupported symbology m
  assert_eq(inspect_escpos(b"\x1D\x6B\x04\x01\x41"), [
    EvUnknown([0x1D, 0x6B, 0x04, 0x01, 0x41]),
  ])
}

///|
test "truncated and malformed qr subcommands yield unknown" {
  // missing pL/pH/fn bytes
  assert_eq(inspect_escpos(b"\x1D\x28\x6B\x03\x00"), [
    EvUnknown([0x1D, 0x28, 0x6B, 0x03, 0x00]),
  ])
  // total declares more bytes than remain
  assert_eq(inspect_escpos(b"\x1D\x28\x6B\x05\x00\x31\x50\x30"), [
    EvUnknown([0x1D, 0x28, 0x6B, 0x05, 0x00, 0x31, 0x50, 0x30]),
  ])
  // total < 2
  assert_eq(inspect_escpos(b"\x1D\x28\x6B\x01\x00\x31"), [
    EvUnknown([0x1D, 0x28, 0x6B, 0x01, 0x00, 0x31]),
  ])
  // unknown fn with well-formed framing consumes exactly the frame
  assert_eq(inspect_escpos(b"\x1D\x28\x6B\x03\x00\x31\x7F\x30\x1B\x40"), [
    EvUnknown([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x7F, 0x30]),
    EvInit,
  ])
  // GS ( with wrong family byte: 1D 28 is unknown prefix, 3F ('?') is parsed as text before 1B 40
  assert_eq(inspect_escpos(b"\x1D\x28\x3F\x1B\x40"), [
    EvUnknown([0x1D, 0x28]),
    EvTextLine("?"),
    EvInit,
  ])
}

///|
test "text run stops before embedded escape prefix" {
  assert_eq(
    inspect_escpos(encode_utf8("ab") + b"\x1B\x40" + encode_utf8("cd\n")),
    [EvTextLine("ab"), EvInit, EvTextLine("cd")],
  )
}

///|
test "EAN-8, UPC-A, ITF, code_page and chinese_mode roundtrip across bytes, JSON and SVG" {
  let receipt = ReceiptBuilder::new(Mm80)
    .code_page(16)
    .chinese_mode(true)
    .barcode(Ean8, "9638507", height=48)
    .barcode(UpcA, "03600029145", height=52)
    .barcode(Itf, "12345670", height=56)
    .chinese_mode(false)
    .build()
  assert_eq(receipt_from_json_string(receipt.to_json_string()), receipt)
  let bytes = receipt.encode_escpos_checked()
  assert_eq(inspect_escpos(bytes), [
    EvInit,
    EvCodePage(16),
    EvChineseMode(true),
    EvBarcodeHeight(48),
    EvBarcode(Ean8, "9638507"),
    EvBarcodeHeight(52),
    EvBarcode(UpcA, "03600029145"),
    EvBarcodeHeight(56),
    EvBarcode(Itf, "12345670"),
    EvChineseMode(false),
  ])
  let disasm = disassemble_escpos(bytes)
  assert_true(disasm.contains("CODE_PAGE 16\n"))
  assert_true(disasm.contains("CHINESE_MODE true\n"))
  assert_true(disasm.contains("BARCODE Ean8 \"9638507\"\n"))
  assert_true(disasm.contains("BARCODE UpcA \"03600029145\"\n"))
  assert_true(disasm.contains("BARCODE Itf \"12345670\"\n"))
  assert_true(disasm.contains("CHINESE_MODE false\n"))
  // Verify exact ISO module counts (EAN-8 = 67, UPC-A = 95, ITF 8 digits = 4 + 4*18 + 5 = 81).
  assert_eq(barcode_modules(Ean8, "9638507").map(m => m.length()), Some(67))
  assert_eq(barcode_modules(Ean8, "9638507"), barcode_modules(Ean8, "96385074"))
  assert_eq(barcode_modules(UpcA, "03600029145").map(m => m.length()), Some(95))
  assert_eq(
    barcode_modules(UpcA, "03600029145"),
    barcode_modules(UpcA, "036000291452"),
  )
  assert_eq(barcode_modules(Itf, "12345670").map(m => m.length()), Some(81))
  let svg = receipt.render_svg()
  assert_false(svg.contains("[INVALID BARCODE]"))
  assert_true(svg.contains("[BARCODE Ean8: 9638507]"))
  assert_true(svg.contains("[BARCODE UpcA: 03600029145]"))
  assert_true(svg.contains("[BARCODE Itf: 12345670]"))
  let text = receipt.render_text()
  assert_true(text.contains("[BARCODE Itf: 12345670]"))
}

///|
test "invalid EAN-8, UPC-A, ITF payloads and out-of-range code pages fail checked encoding" {
  for
    bad_op in [
      Barcode(Ean8, "123456", 40),
      Barcode(Ean8, "1234567a", 40),
      Barcode(UpcA, "1234567890", 40),
      Barcode(UpcA, "12345678901x", 40),
      Barcode(Itf, "123", 40),
      Barcode(Itf, "12ab", 40),
      SelectCodePage(-1),
      SelectCodePage(256),
    ] {
    let r : Receipt = { paper: Mm58, ops: [Init, bad_op], }
    assert_true((Some(r.encode_escpos_checked()) catch { _ => None }) is None)
  }
}

///|
test "invalid GS k data stays within its frame and preserves the next command" {
  assert_eq(inspect_escpos(b"\x1D\x6B\x43\x01X\x1B@"), [
    EvUnknown([29, 107, 67, 1, 88]),
    EvInit,
  ])
  assert_eq(inspect_escpos(b"\x1D\x6B\x46\x03123"), [
    EvUnknown([29, 107, 70, 3, 49, 50, 51]),
  ])
  assert_eq(inspect_escpos(b"\x1D\x6B\x49\x01A"), [
    EvUnknown([29, 107, 73, 1, 65]),
  ])
  assert_eq(inspect_escpos(b"\x1D\x6B\x43\x0C690123456789"), [
    EvBarcode(Ean13, "690123456789"),
  ])
}

///|
test "barcode preview respects byte length after CODE128 prefix and escaping" {
  assert_true(barcode_modules(Code39, String::make(256, 'A')) is None)
  assert_true(barcode_modules(Code128, String::make(254, 'A')) is None)
  assert_true(barcode_modules(Code128, String::make(127, '{')) is None)
  assert_true(barcode_modules(Code128, String::make(253, 'A')) is Some(_))
  assert_true(barcode_modules(Itf, String::make(256, '1')) is None)
}

///|
test "invalid bytes and empty CODE128 set preserve command synchronization" {
  assert_eq(inspect_escpos(b"\x1D\x6B\x45\x02A\xFF\x1B@"), [
    EvUnknown([29, 107, 69, 2, 65, 255]),
    EvInit,
  ])
  assert_eq(inspect_escpos(b"\x1D\x6B\x49\x02{B\x1B@"), [
    EvUnknown([29, 107, 73, 2, 123, 66]),
    EvInit,
  ])
}

///|
test "disassembly quotes binary CODE128 C pairs without adding log lines" {
  let receipt : Receipt = {
    paper: Mm58,
    ops: [Barcode(Code128, "{C\u000A\u0022", 64)],
  }
  let bytes = receipt.encode_escpos_checked()
  assert_eq(bytes_to_hex(bytes), "1D 68 40 1D 6B 49 04 7B 43 0A 22")
  assert_eq(inspect_escpos(bytes), [
    EvBarcodeHeight(64),
    EvBarcode(Code128, "{C\n\""),
  ])
  assert_eq(
    disassemble_escpos(bytes),
    "BARCODE_HEIGHT 64\nBARCODE Code128 \"{C\\n\\\"\"\n",
  )
}

///|
test "disassembly escapes text and QR delimiters and keeps printable Unicode" {
  assert_eq(disassemble_escpos(b"A\"\\\r\tB\n"), "TEXT \"A\\\"\\\\\\r\\tB\"\n")
  let bytes = ReceiptBuilder::new(Mm58)
    .qrcode("小票\n\"\\")
    .build()
    .encode_escpos_checked()
  assert_true(
    disassemble_escpos(bytes).contains("QR_STORE \"小票\\n\\\"\\\\\"\n"),
  )
}
