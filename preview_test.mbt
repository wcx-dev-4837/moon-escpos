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
fn assert_all_lines_width(text : String, expected : Int) -> Unit raise {
  for line in wrap_by_width(text, 100000) {
    if display_width(line) > 0 {
      assert_eq(display_width(line), expected)
    }
  }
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
  let sb = StringBuilder::new()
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
    .qrcode("https://example.com/very/long/order/path/POS-20261209-018?token=abcdef123456")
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
    svg.contains("Tom &amp; Jerry &lt;Store&gt; &quot;旗舰&quot; &apos;A&apos;"),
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
test "render_svg dashed cut line present" {
  let svg = render_svg(apparel_receipt(Mm58))
  assert_true(svg.contains("stroke-dasharray=\"6,4\""))
  assert_true(svg.contains("class=\"cut-line\""))
}

///|
fn svg_header_attr(svg : String, attr : String) -> Int raise {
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