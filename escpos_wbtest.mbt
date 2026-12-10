///|
test "paper width column presets" {
  inspect(PaperWidth::Mm58.columns(), content="32")
  inspect(PaperWidth::Mm80.columns(), content="48")
  inspect(PaperWidth::Custom(42).columns(), content="42")
}

///|
test "escpos init sequence bytes" {
  let bytes = encode_init_sequence()
  inspect(bytes.length(), content="2")
  inspect(bytes[0].to_int(), content="27")
  inspect(bytes[1].to_int(), content="64")
}

///|
test "custom paper width minimum protection" {
  assert_eq(PaperWidth::Custom(4).columns(), 16)
  assert_eq(PaperWidth::Custom(16).columns(), 16)
  assert_eq(PaperWidth::Custom(64).columns(), 64)
}

///|
test "ascii char display width" {
  assert_eq(char_display_width('A'), 1)
  assert_eq(char_display_width(' '), 1)
  assert_eq(char_display_width('~'), 1)
}

///|
test "control char display width is zero" {
  assert_eq(char_display_width('\n'), 0)
  assert_eq(char_display_width('\t'), 0)
  assert_eq(char_display_width('\u0000'), 0)
  assert_eq(char_display_width('\u007F'), 0)
}

///|
test "cjk ideograph display width" {
  assert_eq(char_display_width('中'), 2)
  assert_eq(char_display_width('文'), 2)
  assert_eq(char_display_width('服'), 2)
}

///|
test "fullwidth punctuation and kana display width" {
  assert_eq(char_display_width('　'), 2)
  assert_eq(char_display_width('！'), 2)
  assert_eq(char_display_width('あ'), 2)
  assert_eq(char_display_width('ア'), 2)
}

///|
test "hangul compat ideograph emoji display width" {
  assert_eq(char_display_width('한'), 2)
  assert_eq(char_display_width('豈'), 2)
  assert_eq(char_display_width('🌙'), 2)
}

///|
test "latin extension defaults to single width" {
  assert_eq(char_display_width('é'), 1)
  assert_eq(char_display_width('ß'), 1)
}

///|
test "mixed cjk ascii display_width" {
  assert_eq(display_width("SKU卫衣"), 7)
  assert_eq(display_width(""), 0)
  assert_eq(display_width("abc123"), 6)
}

///|
test "repeat_char basic and non-positive counts" {
  assert_eq(repeat_char('-', 5), "-----")
  assert_eq(repeat_char('=', 0), "")
  assert_eq(repeat_char('*', -3), "")
}

///|
test "pad_text left alignment" {
  assert_eq(pad_text("AB", 5, Left), "AB   ")
  assert_eq(display_width(pad_text("中", 6, Left)), 6)
}

///|
test "pad_text right alignment" {
  assert_eq(pad_text("9.9", 6, Right), "   9.9")
  assert_eq(display_width(pad_text("金额", 8, Right)), 8)
}

///|
test "pad_text center alignment odd gap" {
  assert_eq(pad_text("AB", 5, Center), " AB  ")
  assert_eq(pad_text("X", 4, Center), " X  ")
}

///|
test "pad_text no truncation when already wide" {
  assert_eq(pad_text("ABCDEF", 3, Left), "ABCDEF")
  assert_eq(pad_text("中文", 4, Right), "中文")
}

///|
test "wrap_by_width empty input keeps one empty line" {
  assert_eq(wrap_by_width("", 32), [""])
}

///|
test "wrap_by_width pure ascii" {
  assert_eq(wrap_by_width("abcdefgh", 3), ["abc", "def", "gh"])
}

///|
test "wrap_by_width never splits cjk at odd boundary" {
  // max_cols=3: only one 2-column CJK char fits per line
  assert_eq(wrap_by_width("中文汉字", 3), ["中", "文", "汉", "字"])
  assert_eq(wrap_by_width("中文汉字", 4), ["中文", "汉字"])
}

///|
test "wrap_by_width mixed content boundary" {
  assert_eq(wrap_by_width("a中b文", 3), ["a中", "b文"])
}

///|
test "wrap_by_width newline splits segments" {
  assert_eq(wrap_by_width("ab\ncd", 32), ["ab", "cd"])
  assert_eq(wrap_by_width("\n", 32), ["", ""])
  assert_eq(wrap_by_width("中文\nab", 4), ["中文", "ab"])
}

///|
test "format_kv_line fits on one line" {
  assert_eq(format_kv_line("合计", "99.00", 16), ["合计       99.00"])
  assert_eq(display_width(format_kv_line("合计", "99.00", 16)[0]), 16)
}

///|
test "format_kv_line overflow wraps key then right-aligns value" {
  let lines = format_kv_line("超长会员积分兑换说明备注", "12345", 8)
  assert_eq(lines, ["超长会员", "积分兑换", "说明备注", "   12345"])
}

///|
test "format_row3 80mm short name single row" {
  // 80mm (48 cols): name=30, sep=1, qty=6, sep=1, price=10
  let rows = format_row3("T恤", "x2", "199.00", 48)
  assert_eq(rows.length(), 1)
  assert_eq(display_width(rows[0]), 48)
  // pad_text("x2", 6, Right) == "    x2", pad_text("199.00", 10, Right) == "    199.00"
  assert_eq(
    rows[0],
    pad_text("T恤", 30, Left) + " " + "    x2" + " " + "    199.00",
  )
}

///|
test "format_row3 80mm long apparel name wraps" {
  // "秋冬重磅加绒连帽卫衣外套 (曜石黑/XXL)" = 12 CJK (24) + " (" (2) + 3 CJK (6) + "/XXL)" (5) = 37 cols > 30
  // First 30 cols: 12 CJK (24) + " (" (2) + "曜石" (4) = 30 cols -> "秋冬重磅加绒连帽卫衣外套 (曜石"
  // Remainder: "黑/XXL)" (7 cols)
  let rows = format_row3(
    "秋冬重磅加绒连帽卫衣外套 (曜石黑/XXL)", "x1", "12,999.00", 48,
  )
  assert_eq(rows.length(), 2)
  assert_eq(display_width(rows[0]), 48)
  assert_eq(
    rows[0],
    "秋冬重磅加绒连帽卫衣外套 (曜石" +
    " " +
    "    x1" +
    " " +
    " 12,999.00",
  )
  assert_eq(rows[1], pad_text("黑/XXL)", 30, Left))
  assert_eq(display_width(rows[1]), 30)
}

///|
test "format_row3 58mm shrinks column budget" {
  // 58mm (32 cols): name=17, sep=1, qty=5, sep=1, price=8
  let rows = format_row3("卫衣", "x1", "299.00", 32)
  assert_eq(rows.length(), 1)
  assert_eq(display_width(rows[0]), 32)
  assert_eq(
    rows[0],
    pad_text("卫衣", 17, Left) + " " + "   x1" + " " + "  299.00",
  )
}

///|
test "format_row3 58mm long name continuation lines" {
  // name_cols=17: 8 CJK chars = 16 cols fits on row 1 ("重磅加绒连帽卫衣"); 9th CJK char '曜' wraps to row 2 ("曜石黑XL")
  let rows = format_row3(
    "重磅加绒连帽卫衣曜石黑XL", "x2", "1,299.00", 32,
  )
  assert_eq(rows.length(), 2)
  assert_eq(display_width(rows[0]), 32)
  assert_eq(
    rows[0],
    pad_text("重磅加绒连帽卫衣", 17, Left) +
    " " +
    "   x2" +
    " " +
    "1,299.00",
  )
  assert_eq(rows[1], pad_text("曜石黑XL", 17, Left))
}

///|
test "builder new starts with init op" {
  let receipt = ReceiptBuilder::new(Mm80).build()
  assert_eq(receipt.paper_width(), Mm80)
  assert_eq(receipt.columns(), 48)
  assert_eq(receipt.op_count(), 1)
  assert_eq(receipt.operations()[0], Init)
}

///|
test "builder chain records ops in order" {
  let receipt = ReceiptBuilder::new(Mm58)
    .center()
    .bold(true)
    .text_line("月光服饰")
    .reset_style()
    .left()
    .divider('-')
    .row3("卫衣", "x1", "299.00")
    .kv_line("合计", "299.00")
    .feed(3)
    .cut(Partial)
    .build()
  assert_eq(receipt.op_count(), 11)
  let ops = receipt.operations()
  assert_eq(ops[1], SetAlign(Center))
  assert_eq(ops[2], SetBold(true))
  assert_eq(ops[3], TextLine("月光服饰"))
  assert_eq(ops[4], ResetStyle)
  assert_eq(ops[5], SetAlign(Left))
  assert_eq(ops[6], Divider('-'))
  assert_eq(ops[7], Row3("卫衣", "x1", "299.00"))
  assert_eq(ops[8], KvLine("合计", "299.00"))
  assert_eq(ops[9], Feed(3))
  assert_eq(ops[10], Cut(Partial))
}

///|
test "builder style helpers clamp and record values" {
  let receipt = ReceiptBuilder::new(Mm80)
    .right()
    .underline(Double)
    .invert(true)
    .scale(5, 0)
    .empty_line()
    .build()
  let ops = receipt.operations()
  assert_eq(ops[1], SetAlign(Right))
  assert_eq(ops[2], SetUnderline(Double))
  assert_eq(ops[3], SetInvert(true))
  assert_eq(ops[4], SetScale(2, 1))
  assert_eq(ops[5], TextLine(""))
}

///|
test "builder barcode qrcode feed guards and optional defaults" {
  let receipt = ReceiptBuilder::new(Mm80)
    .barcode(Code128, "MOON-001", height=80)
    .qrcode("https://example.com/r/1", module_size=20, ec=H)
    .qrcode("https://example.com/default")
    .feed(-2)
    .cut(Full)
    .build()
  let ops = receipt.operations()
  assert_eq(ops[1], Barcode(Code128, "MOON-001", 80))
  assert_eq(ops[2], QrCode("https://example.com/r/1", 8, H))
  assert_eq(ops[3], QrCode("https://example.com/default", 6, M))
  assert_eq(ops[4], Feed(0))
  assert_eq(ops[5], Cut(Full))
}
