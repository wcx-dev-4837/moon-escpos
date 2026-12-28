///|
fn apparel_receipt(paper : PaperWidth) -> Receipt {
  ReceiptBuilder::new(paper)
  .center()
  .bold(true)
  .scale(2, 2)
  .text_line("MOON APPAREL 旗舰店")
  .reset_style()
  .divider('-')
  .row3("重磅加绒连帽卫衣 (黑色/XL)", "x1", "299.00")
  .row3("直筒牛仔长裤 (复古蓝/L)", "x1", "259.00")
  .divider('-')
  .kv_line("实付金额 (微信支付)", "RMB 498.00")
  .barcode(Code128, "POS-20261209-018")
  .qrcode("https://example.com/order/POS-20261209-018")
  .feed(2)
  .cut(Partial)
  .build()
}

///|
fn assert_all_lines_width(text : String, expected : Int32) -> Unit raise {
  for line in wrap_by_width(text, 100000) {
    if display_width(line) > 0 {
      assert_eq(display_width(line), expected)
    }
  }
}

///|
test "narrow paper keeps long fields barcodes and Chinese names in frame" {
  assert_eq(wrap_by_width("中文", 1), ["中", "文"])
  assert_eq(wrap_by_width("A\r\nB", 4), ["A", "B"])
  assert_eq(format_kv_line("K", "12345", 4), ["K", "1234", "   5"])
  for width in [16, 17, 20, 21, 32, 48] {
    let receipt = ReceiptBuilder::new(Custom(width))
      .kv_line("单号", repeat_char('长', 32))
      .kv_line("A\nB", "1\n2")
      .row3("商品", "x1000000", "30000000.00")
      .row3("衣服", "x1", "1.00")
      .row3("货号", "1\n2", repeat_char('9', 52))
      .row4("商品/规格", "单价", "数量", "金额")
      .row4("羊毛混纺西装外套 (深灰/L)", "899.00", "x2", "1798.00")
      .row4("超长字段", "999999.99", "x1000", "999999990.00")
      .barcode(Code39, "ABC")
      .build()
    assert_all_lines_width(receipt.render_text(), width + 4)
    for event in inspect_escpos(receipt.encode_escpos()) {
      if event is EvTextLine(s) {
        assert_true(display_width(s) <= width)
      }
    }
    assert_true(receipt.render_text().contains("30000000.00"))
  }
}

///|
test "scaled dividers and table rows use identical line breaks in all outputs" {
  for paper in [PaperWidth::Custom(16), Mm58, Mm80] {
    let receipt = ReceiptBuilder::new(paper)
      .scale(2, 1)
      .divider('-')
      .kv_line("合计", "1250.00")
      .row3("外套", "x10", "1250.00")
      .build()
    let cols = receipt.columns()
    let preview = wrap_by_width(receipt.render_text(), 10000)
    let svg = receipt.render_svg()
    let mut i = 1
    for event in inspect_escpos(receipt.encode_escpos()) {
      if event is EvTextLine(s) {
        assert_true(display_width(s) <= cols / 2)
        assert_eq(preview[i], "| " + pad_text(s, cols, Left) + " |")
        assert_true(svg.contains(">\{s}</text>"))
        i += 1
      }
    }
    assert_eq(preview.length(), i + 2)
  }
}

///|
test "mid-receipt initialization restores all printer defaults" {
  let receipt : Receipt = {
    paper: Custom(16),
    ops: [
      Init,
      SetAlign(Right),
      SetBold(true),
      SetInvert(true),
      SetUnderline(Single),
      SetScale(2, 2),
      Init,
      TextLine("1234567890"),
    ],
  }
  assert_eq(
    inspect_escpos(receipt.encode_escpos()).last(),
    Some(EvTextLine("1234567890")),
  )
  let plain = ReceiptBuilder::new(Custom(16)).text_line("1234567890").build()
  assert_eq(receipt.render_text(), plain.render_text())
  assert_eq(receipt.render_svg(), plain.render_svg())
}

///|
test "independent SVG width and height and narrow QR fit the paper" {
  let svg = ReceiptBuilder::new(Custom(16))
    .scale(2, 1)
    .text_line("BIG")
    .scale(1, 2)
    .text_line("TALL")
    .qrcode("order", module_size=8)
    .pulse_drawer()
    .build()
    .render_svg()
  assert_true(svg.contains("textLength=\"48\""))
  assert_true(svg.contains("textLength=\"32\""))
  assert_false(svg.contains("x=\"-"))
}

///|
test "text raster preview honors horizontal and vertical scaling" {
  let bmp = MonoBitmap::from_ascii_art(["#"])
  for
    (mode, glyph) in [
      (RasterMode::Normal, "▀"),
      (DoubleWidth, "▀▀"),
      (DoubleHeight, "█"),
      (Quadruple, "██"),
    ] {
    let receipt = ReceiptBuilder::new(Custom(16))
      .raster_image(bmp, mode~)
      .build()
    assert_eq(
      wrap_by_width(receipt.render_text(), 100)[1],
      "| " + pad_text(glyph, 16, Left) + " |",
    )
  }
}

///|
test "preview feeds use the same line count as encoded ESC d" {
  let many = ReceiptBuilder::new(Mm58).feed(300).build()
  let limit = ReceiptBuilder::new(Mm58).feed(255).build()
  assert_eq(many.render_text(), limit.render_text())
  assert_eq(many.render_svg(), limit.render_svg())
}

///|
test "render_text 58mm every line exact width" {
  let receipt = apparel_receipt(Mm58)
  let text = render_text(receipt)
  assert_all_lines_width(text, receipt.columns() + 4)
}

///|
test "render_text 80mm every line exact width" {
  let receipt = apparel_receipt(Mm80)
  let text = receipt.render_text()
  assert_all_lines_width(text, receipt.columns() + 4)
}

///|
test "render_text custom paper every line exact width" {
  let receipt = apparel_receipt(Custom(40))
  assert_all_lines_width(render_text(receipt), 44)
}

///|
test "render_text top border and bottom border when no cut" {
  let receipt = ReceiptBuilder::new(Mm58).text_line("hello").build()
  let text = render_text(receipt)
  let lines = wrap_by_width(text, 100000)
  let border = "+" + repeat_char('-', 34) + "+"
  assert_eq(lines[0], border)
  assert_eq(lines[lines.length() - 2], border)
}

///|
test "render_text partial cut marker exact width" {
  let receipt = ReceiptBuilder::new(Mm58).text_line("x").cut(Partial).build()
  let text = render_text(receipt)
  assert_true(text.contains("- - -"))
  assert_all_lines_width(text, 36)
  // Ends with the cut line itself: no extra bottom border appended.
  let sb = StringBuilder()
  for i in 0..<34 {
    sb.write_char(if i % 2 == 0 { '-' } else { ' ' })
  }
  assert_true(text.has_suffix("+" + sb.to_string() + "+\n"))
}

///|
test "render_text full cut marker exact width" {
  let receipt = ReceiptBuilder::new(Mm80).text_line("x").cut(Full).build()
  let text = render_text(receipt)
  assert_true(text.contains("+" + repeat_char('=', 50) + "+"))
  assert_all_lines_width(text, 52)
}

///|
test "render_text barcode marker appears centered" {
  let receipt = ReceiptBuilder::new(Mm80)
    .barcode(Ean13, "6901234567892")
    .build()
  let text = render_text(receipt)
  assert_true(text.contains("|| ||| | |||| | || |||"))
  assert_true(text.contains("[BARCODE Ean13: 6901234567892]"))
  assert_all_lines_width(text, 52)
}

///|
test "render_text qr marker appears with ec level" {
  let receipt = ReceiptBuilder::new(Mm80)
    .qrcode("https://moon.example/o/1", ec=H)
    .build()
  let text = render_text(receipt)
  assert_true(text.contains("[QR (H): https://moon.example/o/1]"))
  assert_all_lines_width(text, 52)
}

///|
test "render_text long qr payload wraps within frame" {
  let receipt = ReceiptBuilder::new(Mm58)
    .qrcode(
      "https://example.com/very/long/order/path/POS-20261209-018?token=abcdef123456",
    )
    .build()
  assert_all_lines_width(render_text(receipt), 36)
}

///|
test "render_text alignment tracking and reset" {
  let receipt = ReceiptBuilder::new(Mm58)
    .right()
    .text_line("R")
    .reset_style()
    .text_line("L")
    .build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + repeat_char(' ', 31) + "R |")
  assert_eq(lines[2], "| L" + repeat_char(' ', 31) + " |")
}

///|
test "render_text scale halves effective columns" {
  let receipt = ReceiptBuilder::new(Mm58)
    .scale(2, 1)
    .text_line("ABCDEFGHIJKLMNOPQR")
    .build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + pad_text("ABCDEFGHIJKLMNOP", 32, Left) + " |")
  assert_eq(lines[2], "| " + pad_text("QR", 32, Left) + " |")
}

///|
test "render_text cjk divider repeats by display width" {
  let receipt = ReceiptBuilder::new(Mm58).divider('＝').build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + repeat_char('＝', 16) + " |")
  assert_all_lines_width(render_text(receipt), 36)
}

///|
test "render_text feed emits blank framed lines" {
  let receipt = ReceiptBuilder::new(Mm58).feed(3).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  let blank = "| " + repeat_char(' ', 32) + " |"
  assert_eq(lines[1], blank)
  assert_eq(lines[2], blank)
  assert_eq(lines[3], blank)
}

///|
test "wide raster preview fits the printable area without losing the last pixel" {
  let bitmap = MonoBitmap::from_ascii_art([repeat_char('#', 127) + ".#"])
  let svg = ReceiptBuilder::new(Custom(16))
    .center()
    .raster_image(bitmap)
    .text_line("after")
    .build()
    .render_svg()
  assert_false(svg.contains("x=\"-"))
  assert_true(svg.contains("viewBox=\"0 0 258 2\""))
  assert_true(svg.contains("class=\"raster-dot\" x=\"256\""))
  assert_true(svg.contains(">after</text>"))
}

///|
test "control characters cannot break XML and divider framing" {
  assert_eq(xml_escape("A\u{00}B\u{0B}C"), "ABC")
  let receipt = ReceiptBuilder::new(Custom(16)).divider('\n').build()
  assert_all_lines_width(receipt.render_text(), 20)
  assert_eq(inspect_escpos(receipt.encode_escpos()), [EvInit, EvTextLine("")])
}

///|
test "xml_escape all five special characters" {
  assert_eq(xml_escape("&"), "&amp;")
  assert_eq(xml_escape("<"), "&lt;")
  assert_eq(xml_escape(">"), "&gt;")
  assert_eq(xml_escape("\""), "&quot;")
  assert_eq(xml_escape("'"), "&apos;")
  assert_eq(
    xml_escape("<a href=\"x\">&'tom's</a>"),
    "&lt;a href=&quot;x&quot;&gt;&amp;&apos;tom&apos;s&lt;/a&gt;",
  )
  assert_eq(xml_escape("plain 中文"), "plain 中文")
}

///|
test "render_svg starts and ends with svg tags" {
  let svg = render_svg(apparel_receipt(Mm80))
  assert_true(svg.has_prefix("<svg"))
  assert_true(svg.has_suffix("</svg>"))
}

///|
test "render_svg contains escaped store text" {
  let receipt = ReceiptBuilder::new(Mm80)
    .text_line("Tom & Jerry <Store> \"旗舰\" 'A'")
    .build()
  let svg = receipt.render_svg()
  assert_true(
    svg.contains(
      "Tom &amp; Jerry &lt;Store&gt; &quot;旗舰&quot; &apos;A&apos;",
    ),
  )
  assert_true(!svg.contains("<Store>"))
}

///|
test "render_svg paper rect colors" {
  let svg = render_svg(apparel_receipt(Mm58))
  assert_true(svg.contains("fill=\"#FAF9F5\""))
  assert_true(svg.contains("stroke=\"#D8D5CC\""))
}

///|
test "render_svg invert produces dark rect and white text" {
  let receipt = ReceiptBuilder::new(Mm80)
    .invert(true)
    .text_line("SALE 全场五折")
    .build()
  let svg = render_svg(receipt)
  assert_true(svg.contains("fill=\"#1A1A1A\""))
  assert_true(svg.contains("fill=\"#FFFFFF\""))
}

///|
test "render_svg bold underline and scale attributes" {
  let receipt = ReceiptBuilder::new(Mm80)
    .bold(true)
    .underline(Single)
    .scale(2, 2)
    .text_line("BIG")
    .build()
  let svg = render_svg(receipt)
  assert_true(svg.contains("font-weight=\"bold\""))
  assert_true(svg.contains("text-decoration=\"underline\""))
  assert_true(svg.contains("font-size=\"28\""))
  assert_true(svg.contains("xml:space=\"preserve\""))
}

///|
test "render_svg barcode and qr shapes present" {
  let svg = render_svg(apparel_receipt(Mm80))
  assert_true(svg.contains("class=\"barcode-bar\""))
  assert_true(svg.contains("class=\"qr-module\""))
  assert_true(svg.contains("[BARCODE Code128: POS-20261209-018]"))
}

///|
test "scannable 1D barcode encoders match ISO module counts parities and check digits" {
  // CODE128 table invariant: 106 symbols of 11 modules (even dark modules) + 13-module stop
  assert_eq(code128_widths.length(), 107)
  let seen : Map[String, Bool] = Map([])
  for i in 0..<106 {
    let w = code128_widths[i]
    assert_eq(w.length(), 6)
    seen[w] = true
    let mut total = 0
    let mut dark = 0
    for idx, c in w {
      let v = c.to_int() - '0'.to_int()
      assert_true(v >= 1 && v <= 4)
      total += v
      if idx % 2 == 0 {
        dark += v
      }
    }
    assert_eq(total, 11)
    assert_eq(dark % 2, 0)
  }
  assert_eq(seen.length(), 106)
  // EAN-13: 12-digit auto check digit matches explicit 13-digit 6901234567892 (95 modules)
  guard barcode_modules(Ean13, "690123456789") is Some(m12) else {
    fail("expected 12-digit EAN-13 modules")
  }
  guard barcode_modules(Ean13, "6901234567892") is Some(m13) else {
    fail("expected 13-digit EAN-13 modules")
  }
  assert_eq(m12.length(), 95)
  assert_eq(m12, m13)
  assert_eq(m13[:3].to_owned(), [true, false, true])
  assert_eq(m13[45:50].to_owned(), [false, true, false, true, false])
  assert_eq(m13[92:].to_owned(), [true, false, true])
  // CODE39: "*MOON*" == "MOON", 6 symbols * 15 modules + 5 gaps = 95 modules
  guard barcode_modules(Code39, "MOON") is Some(c39) else {
    fail("expected CODE39 modules")
  }
  assert_eq(c39.length(), 95)
  assert_eq(barcode_modules(Code39, "*MOON*"), Some(c39))
  // CODE128: Start-B + 8 chars + checksum + 13-module stop = 10 * 11 + 13 = 123 modules
  guard barcode_modules(Code128, "MOON-001") is Some(c128) else {
    fail("expected CODE128 modules")
  }
  assert_eq(c128.length(), 123)
  assert_eq(barcode_modules(Code128, "{BMOON-001"), Some(c128))
  // Long CODE128 on 58mm scales cleanly in a nested SVG viewport without negative coords
  let wide_svg = ReceiptBuilder::new(Mm58)
    .barcode(Code128, "POS-20261209-018-LONG")
    .build()
    .render_svg()
  assert_true(wide_svg.contains("preserveAspectRatio=\"none\""))
  assert_false(wide_svg.contains("x=\"-"))
}

///|
test "render_svg dashed cut line present" {
  let svg = render_svg(apparel_receipt(Mm58))
  assert_true(svg.contains("stroke-dasharray=\"6,4\""))
  assert_true(svg.contains("class=\"cut-line\""))
}

///|
fn svg_header_attr(svg : String, attr : String) -> Int32 raise {
  let header = wrap_by_width(svg, 100000)[0]
  let marker = attr + "=\""
  let chars = header.to_array()
  let mchars = marker.to_array()
  let mut start = -1
  for i in 0..<(chars.length() - mchars.length() + 1) {
    let mut matched = true
    for j in 0..<mchars.length() {
      if chars[i + j] != mchars[j] {
        matched = false
        break
      }
    }
    if matched {
      start = i + mchars.length()
      break
    }
  }
  assert_true(start >= 0)
  let mut value = 0
  let mut k = start
  while k < chars.length() && chars[k] >= '0' && chars[k] <= '9' {
    value = value * 10 + (chars[k].to_int() - '0'.to_int())
    k += 1
  }
  value
}

///|
test "render_svg positive width and height" {
  let svg = render_svg(apparel_receipt(Mm80))
  let w = svg_header_attr(svg, "width")
  let h = svg_header_attr(svg, "height")
  assert_eq(w, 416)
  assert_true(h > 0)
  assert_true(h > w)
}

///|
test "render_svg deterministic output" {
  let receipt = apparel_receipt(Mm80)
  assert_eq(render_svg(receipt), render_svg(receipt))
}

///|
test "render_text snapshot small receipt" {
  let receipt = ReceiptBuilder::new(Custom(16)).text_line("OK").build()
  inspect(
    render_text(receipt),
    content=(
      #|+------------------+
      #|| OK               |
      #|+------------------+
      #|
    ),
  )
}

///|
test "CODE128 SVG uses the printer bytes, including set C, SHIFT and FNC1" {
  // ASCII 0,1,2,3 in set C represent pairs 48,49,50,51.
  assert_eq(code128_symbols("{C0123"), Some([105, 48, 49, 50, 51]))
  assert_eq(code128_symbols("{C\u000C\u0022\u0038"), Some([105, 12, 34, 56]))
  assert_eq(
    code128_symbols("{B{{{1{C\u000C{A{SaA"),
    Some([104, 91, 102, 99, 12, 101, 98, 65, 33]),
  )
  guard barcode_modules(Code128, "{C0123") is Some(modules) else {
    fail("expected a CODE128 symbol")
  }
  // (105 + 48 + 2*49 + 3*50 + 4*51) mod 103 = 90.
  let expected : Array[Bool] = []
  for sym in [105, 48, 49, 50, 51, 90, 106] {
    append_code128_symbol(expected, sym)
  }
  assert_eq(modules, expected)
}

///|
test "CODE39 accepts each optional start and stop independently" {
  let expected = barcode_modules(Code39, "SKU")
  assert_true(expected is Some(_))
  for code in ["*SKU", "SKU*", "*SKU*"] {
    assert_eq(barcode_modules(Code39, code), expected)
  }
}

///|
test "invalid barcodes never render invented bars or emit partial commands" {
  for
    (system, data) in [
      (BarcodeSystem::Code39, "A*B"),
      (Code39, "**"),
      (Code128, "{B"),
      (Code128, "{Aabc"),
      (Code128, "{Cd"),
      (Code128, "{B{S"),
      (Code128, "{B{X"),
    ] {
    let receipt = ReceiptBuilder::new(Mm58).barcode(system, data).build()
    assert_eq(receipt.encode_escpos(), b"")
    let svg = receipt.render_svg()
    assert_true(svg.contains("[INVALID BARCODE]"))
    assert_false(svg.contains("barcode-bar"))
  }
}

///|
test "JSON beep previews show the same effective limits as the encoded frame" {
  let raw =
    #|{"paper":{"kind":"mm58"},"ops":[{"op":"beep","count":0,"duration":11},{"op":"beep","count":10,"duration":-1}]}
  let r = receipt_from_json_string(raw)
  assert_eq(bytes_to_hex(r.encode_escpos_checked()), "1B 42 01 09 1B 42 09 01")
  let text = r.render_text()
  let svg = r.render_svg()
  for label in ["[BEEP: 1x (unit 9)]", "[BEEP: 9x (unit 1)]"] {
    assert_true(text.contains(label))
    assert_true(svg.contains(label))
  }
  assert_eq(r.operations(), [Beep(0, 11), Beep(10, -1)])
}
