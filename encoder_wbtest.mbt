///|
fn encode_ops(paper : PaperWidth, ops : Array[ReceiptOp]) -> Bytes {
  encode_escpos({ paper, ops, })
}

///|
test "encode_utf8 ascii" {
  assert_eq(bytes_to_hex(encode_utf8("A")), "41")
  assert_eq(bytes_to_hex(encode_utf8("Hi!")), "48 69 21")
  assert_eq(bytes_to_hex(encode_utf8("")), "")
}

///|
test "encode_utf8 two byte latin extension" {
  // é = U+00E9 -> C3 A9; ß = U+00DF -> C3 9F
  assert_eq(bytes_to_hex(encode_utf8("é")), "C3 A9")
  assert_eq(bytes_to_hex(encode_utf8("ß")), "C3 9F")
}

///|
test "encode_utf8 three byte cjk" {
  // 中 = U+4E2D -> E4 B8 AD; 文 = U+6587 -> E6 96 87
  assert_eq(bytes_to_hex(encode_utf8("中")), "E4 B8 AD")
  assert_eq(bytes_to_hex(encode_utf8("中文")), "E4 B8 AD E6 96 87")
}

///|
test "encode_utf8 four byte emoji" {
  // 🌙 = U+1F319 -> F0 9F 8C 99
  assert_eq(bytes_to_hex(encode_utf8("🌙")), "F0 9F 8C 99")
  assert_eq(encode_utf8("🌙").length(), 4)
}

///|
test "bytes_to_hex empty and formatting" {
  assert_eq(bytes_to_hex(b""), "")
  assert_eq(bytes_to_hex(b"\x1B\x40"), "1B 40")
  assert_eq(bytes_to_hex(b"\x00\x0F\xFF"), "00 0F FF")
}

///|
test "init command hex" {
  let bytes = encode_ops(Mm80, [Init])
  assert_eq(bytes_to_hex(bytes), "1B 40")
}

///|
test "set align command hex" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetAlign(Left)])), "1B 61 00")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetAlign(Center)])), "1B 61 01")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetAlign(Right)])), "1B 61 02")
}

///|
test "set bold command hex" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetBold(false)])), "1B 45 00")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetBold(true)])), "1B 45 01")
}

///|
test "set underline command hex" {
  assert_eq(
    bytes_to_hex(encode_ops(Mm80, [SetUnderline(NoUnderline)])),
    "1B 2D 00",
  )
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetUnderline(Single)])), "1B 2D 01")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetUnderline(Double)])), "1B 2D 02")
}

///|
test "set invert command hex" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetInvert(false)])), "1D 42 00")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetInvert(true)])), "1D 42 01")
}

///|
test "set scale command hex and clamping" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetScale(1, 1)])), "1D 21 00")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetScale(2, 2)])), "1D 21 11")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetScale(8, 8)])), "1D 21 77")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [SetScale(0, 99)])), "1D 21 07")
}

///|
test "reset style command hex" {
  assert_eq(
    bytes_to_hex(encode_ops(Mm80, [ResetStyle])),
    "1B 61 00 1B 45 00 1B 2D 00 1D 42 00 1D 21 00",
  )
}

///|
test "text line utf8 payload with line feed" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [TextLine("AB")])), "41 42 0A")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [TextLine("")])), "0A")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [TextLine("中")])), "E4 B8 AD 0A")
}

///|
test "text line wraps at paper width" {
  // Mm58 = 32 cols: 40 ASCII chars wrap into 32 + 8
  let s = repeat_char('a', 40)
  let bytes = encode_ops(Mm58, [TextLine(s)])
  let expected = repeat_char('a', 32) + "\n" + repeat_char('a', 8) + "\n"
  assert_eq(bytes_to_hex(bytes), bytes_to_hex(encode_utf8(expected)))
}

///|
test "scaled text uses effective column width" {
  // scale w=2 on 32-col paper -> effective 16 cols
  let bytes = encode_ops(Mm58, [SetScale(2, 2), TextLine(repeat_char('b', 20))])
  let expected = "1D 21 11 " +
    bytes_to_hex(encode_utf8(repeat_char('b', 16) + "\n")) +
    " " +
    bytes_to_hex(encode_utf8(repeat_char('b', 4) + "\n"))
  assert_eq(bytes_to_hex(bytes), expected)
}

///|
test "reset style restores full column width after scale" {
  let bytes = encode_ops(Mm58, [
    SetScale(2, 1),
    ResetStyle,
    TextLine(repeat_char('c', 32)),
  ])
  let expected = "1D 21 10 1B 61 00 1B 45 00 1B 2D 00 1D 42 00 1D 21 00 " +
    bytes_to_hex(encode_utf8(repeat_char('c', 32) + "\n"))
  assert_eq(bytes_to_hex(bytes), expected)
}

///|
test "divider repeats char across effective columns" {
  assert_eq(
    bytes_to_hex(encode_ops(Mm58, [Divider('-')])),
    bytes_to_hex(encode_utf8(repeat_char('-', 32) + "\n")),
  )
  // CJK divider under 2x scale: 48/2 = 24 columns -> 12 CJK chars
  let bytes = encode_ops(Mm80, [SetScale(2, 1), Divider('＝')])
  let tail = bytes_to_hex(encode_utf8(repeat_char('＝', 12) + "\n"))
  assert_eq(bytes_to_hex(bytes), "1D 21 10 " + tail)
}

///|
test "kv line layout encoded with line feeds" {
  let bytes = encode_ops(Mm58, [KvLine("合计", "99.00")])
  let lines = format_kv_line("合计", "99.00", 32)
  let expected = StringBuilder()
  for line in lines {
    expected.write_string(line)
    expected.write_char('\n')
  }
  assert_eq(
    bytes_to_hex(bytes),
    bytes_to_hex(encode_utf8(expected.to_string())),
  )
}

///|
test "row3 layout encoded with line feeds" {
  let bytes = encode_ops(Mm80, [Row3("卫衣", "x1", "299.00")])
  let lines = format_row3("卫衣", "x1", "299.00", 48)
  let expected = StringBuilder()
  for line in lines {
    expected.write_string(line)
    expected.write_char('\n')
  }
  assert_eq(
    bytes_to_hex(bytes),
    bytes_to_hex(encode_utf8(expected.to_string())),
  )
}

///|
test "unencodable fields do not emit partial receipts or wrap length bytes" {
  for
    op in [
      ReceiptOp::Barcode(Code39, repeat_char('A', 256), 64),
      Barcode(Code128, repeat_char('A', 254), 64),
      Barcode(Ean13, "12345678901x", 64),
      QrCode(repeat_char('中', 2364), 6, M),
      QrCode("", 6, M),
      RasterImage({ width: 8, height: 2, data: b"\x80", }, Normal),
      RasterImage({ width: 524288, height: 1, data: b"", }, Normal),
    ] {
    let receipt : Receipt = {
      paper: Mm58,
      ops: [Init, TextLine("A"), op, Cut(Full)],
    }
    assert_eq(receipt.encode_escpos().length(), 0)
  }
}

///|
test "largest supported packet lengths preserve the following cut" {
  let code = repeat_char('A', 253)
  let qr = repeat_char('1', 7089)
  let events = ops_events(Mm80, [
    Barcode(Code128, code, 45),
    QrCode(qr, 1, L),
    Cut(Full),
  ])
  assert_true(events.contains(EvBarcode(Code128, "{B" + code)))
  assert_true(events.contains(EvQrStore(qr)))
  assert_eq(events.last(), Some(EvCut(Full)))
}

///|
test "plain CODE128 data starting with a literal brace still selects code set B" {
  assert_eq(ops_events(Mm58, [Barcode(Code128, "{123}", 35)]), [
    EvInit,
    EvBarcodeHeight(35),
    EvBarcode(Code128, "{B{{123}"),
  ])
}

///|
test "CLI reports invalid barcode and QR data and skips an empty return URL" {
  assert_true(
    run_cli_args(["--format", "hex", "--barcode", "abc"][:]).has_prefix(
      "error:",
    ),
  )
  assert_true(
    run_cli_args(["--format", "all", "--qr", repeat_char('1', 7090)][:]).has_prefix(
      "error:",
    ),
  )
  let out = run_cli_args(["--format", "disasm", "--qr", ""][:])
  assert_true(out.contains("CUT Partial"))
  assert_false(out.contains("QR_"))
  assert_false(out.contains("退换货政策"))
}

///|
test "barcode ean13 function B framing" {
  let bytes = encode_ops(Mm80, [Barcode(Ean13, "6901234567892", 80)])
  assert_eq(
    bytes_to_hex(bytes),
    "1D 68 50 1D 6B 43 0D " + bytes_to_hex(encode_utf8("6901234567892")),
  )
}

///|
test "barcode code39 function B framing" {
  let bytes = encode_ops(Mm80, [Barcode(Code39, "MOON", 64)])
  assert_eq(
    bytes_to_hex(bytes),
    "1D 68 40 1D 6B 45 04 " + bytes_to_hex(encode_utf8("MOON")),
  )
}

///|
test "barcode code128 prepends code set B selector" {
  let bytes = encode_ops(Mm80, [Barcode(Code128, "MOON-001", 64)])
  // "{B" + "MOON-001" = 10 bytes payload
  assert_eq(
    bytes_to_hex(bytes),
    "1D 68 40 1D 6B 49 0A " + bytes_to_hex(encode_utf8("{BMOON-001")),
  )
}

///|
test "barcode code128 keeps existing code set prefix" {
  let bytes = encode_ops(Mm80, [Barcode(Code128, "{C0123", 64)])
  assert_eq(
    bytes_to_hex(bytes),
    "1D 68 40 1D 6B 49 06 " + bytes_to_hex(encode_utf8("{C0123")),
  )
}

///|
test "barcode height clamped to 1..255" {
  let low = encode_ops(Mm80, [Barcode(Code39, "A", 0)])
  assert_eq(bytes_to_hex(low), "1D 68 01 1D 6B 45 01 41")
  let high = encode_ops(Mm80, [Barcode(Code39, "A", 999)])
  assert_eq(bytes_to_hex(high), "1D 68 FF 1D 6B 45 01 41")
}

///|
test "qrcode five step sequence with pL pH framing" {
  let bytes = encode_ops(Mm80, [QrCode("AB", 6, M)])
  // store: k=2, total=k+3=5 -> pL=05 pH=00
  assert_eq(
    bytes_to_hex(bytes),
    "1D 28 6B 04 00 31 41 32 00 " +
    "1D 28 6B 03 00 31 43 06 " +
    "1D 28 6B 03 00 31 45 31 " +
    "1D 28 6B 05 00 31 50 30 41 42 " +
    "1D 28 6B 03 00 31 51 30",
  )
}

///|
test "qrcode ec levels and size clamping" {
  let l = encode_ops(Mm80, [QrCode("X", 0, L)])
  assert_eq(
    bytes_to_hex(l),
    "1D 28 6B 04 00 31 41 32 00 1D 28 6B 03 00 31 43 01 " +
    "1D 28 6B 03 00 31 45 30 1D 28 6B 04 00 31 50 30 58 " +
    "1D 28 6B 03 00 31 51 30",
  )
  let h = encode_ops(Mm80, [QrCode("X", 99, H)])
  assert_eq(
    bytes_to_hex(h),
    "1D 28 6B 04 00 31 41 32 00 1D 28 6B 03 00 31 43 08 " +
    "1D 28 6B 03 00 31 45 33 1D 28 6B 04 00 31 50 30 58 " +
    "1D 28 6B 03 00 31 51 30",
  )
  let q = encode_ops(Mm80, [QrCode("X", 4, Q)])
  assert_eq(
    bytes_to_hex(q),
    "1D 28 6B 04 00 31 41 32 00 1D 28 6B 03 00 31 43 04 " +
    "1D 28 6B 03 00 31 45 32 1D 28 6B 04 00 31 50 30 58 " +
    "1D 28 6B 03 00 31 51 30",
  )
}

///|
test "qrcode multibyte payload length counts utf8 bytes" {
  let bytes = encode_ops(Mm80, [QrCode("中", 3, M)])
  // 中 is 3 UTF-8 bytes -> total = 6 -> pL=06
  assert_eq(
    bytes_to_hex(bytes),
    "1D 28 6B 04 00 31 41 32 00 1D 28 6B 03 00 31 43 03 " +
    "1D 28 6B 03 00 31 45 31 1D 28 6B 06 00 31 50 30 E4 B8 AD " +
    "1D 28 6B 03 00 31 51 30",
  )
}

///|
test "feed command emits only for positive n and clamps to 255" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [Feed(0)])), "")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [Feed(-3)])), "")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [Feed(3)])), "1B 64 03")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [Feed(300)])), "1B 64 FF")
}

///|
test "cut command hex" {
  assert_eq(bytes_to_hex(encode_ops(Mm80, [Cut(Full)])), "1D 56 00")
  assert_eq(bytes_to_hex(encode_ops(Mm80, [Cut(Partial)])), "1D 56 01")
}

///|
test "receipt method matches free function" {
  let receipt = ReceiptBuilder::new(Mm58)
    .text_line("你好")
    .cut(Partial)
    .build()
  assert_eq(
    bytes_to_hex(receipt.encode_escpos()),
    bytes_to_hex(encode_escpos(receipt)),
  )
}

///|
test "full apparel receipt encode" {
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
    .kv_line("合计", "299.00")
    .barcode(Code128, "MOON-001", height=80)
    .qrcode("https://example.com/r/1", module_size=6, ec=M)
    .feed(3)
    .cut(Partial)
    .build()
  let expected = StringBuilder()
  expected.write_string("1B 40 1B 61 01 1B 45 01 1D 21 11 ")
  // scaled title: 48/2 = 24 effective cols, 8-col title fits on one line
  expected.write_string(bytes_to_hex(encode_utf8("月光服饰\n")))
  expected.write_string(
    " 1B 61 00 1B 45 00 1B 2D 00 1D 42 00 1D 21 00 1B 61 01 ",
  )
  expected.write_string(bytes_to_hex(encode_utf8("MOON APPAREL\n")))
  expected.write_string(" 1B 61 00 ")
  expected.write_string(bytes_to_hex(encode_utf8(repeat_char('-', 48) + "\n")))
  for line in format_row3("卫衣", "x1", "299.00", 48) {
    expected.write_char(' ')
    expected.write_string(bytes_to_hex(encode_utf8(line + "\n")))
  }
  for line in format_kv_line("合计", "299.00", 48) {
    expected.write_char(' ')
    expected.write_string(bytes_to_hex(encode_utf8(line + "\n")))
  }
  expected.write_string(" 1D 68 50 1D 6B 49 0A ")
  expected.write_string(bytes_to_hex(encode_utf8("{BMOON-001")))
  let qr_data = "https://example.com/r/1"
  // 23 ASCII bytes + 3 -> total = 26 -> pL=1A pH=00
  expected.write_string(" 1D 28 6B 04 00 31 41 32 00 1D 28 6B 03 00 31 43 06 ")
  expected.write_string("1D 28 6B 03 00 31 45 31 1D 28 6B 1A 00 31 50 30 ")
  expected.write_string(bytes_to_hex(encode_utf8(qr_data)))
  expected.write_string(" 1D 28 6B 03 00 31 51 30 1B 64 03 1D 56 01")
  assert_eq(bytes_to_hex(receipt.encode_escpos()), expected.to_string())
}

///|
test "printer control prefixes are rejected in plain text but preserved in QR data" {
  for prefix in ["\u001B", "\u001C", "\u001D", "\u0010"] {
    let receipt = ReceiptBuilder::new(Mm58)
      .kv_line("ID", "A" + prefix + "B")
      .build()
    assert_true(
      try receipt.encode_escpos_checked() catch {
        _ => true
      } noraise {
        _ => false
      },
    )
    assert_eq(receipt.encode_escpos(), b"")
  }
  let data = "A\u001BB"
  let qr = ReceiptBuilder::new(Mm58).qrcode(data).build()
  assert_true(
    inspect_escpos(qr.encode_escpos_checked()).contains(EvQrStore(data)),
  )
}
