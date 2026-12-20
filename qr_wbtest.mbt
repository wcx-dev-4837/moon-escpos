///|
test "SVG chooses the version for the requested correction level and reserves a quiet zone" {
  for (level, side) in [(QrEcLevel::L, 29), (M, 33), (Q, 33), (H, 37)] {
    let svg = ReceiptBuilder::new(Mm58)
      .qrcode(repeat_char('a', 15), ec=level)
      .build()
      .render_svg()
    assert_true(svg.contains("viewBox=\"0 0 \{side} \{side}\""))
  }
}

///|
test "oversize data never produces a fake QR symbol" {
  let svg = ReceiptBuilder::new(Mm80)
    .qrcode(repeat_char('a', 2332))
    .build()
    .render_svg()
  assert_false(svg.contains("qr-module"))
  assert_true(svg.contains("QR TOO LONG"))
}

///|
test "non-ASCII QR payload prepends UTF-8 ECI 26 before the byte segment" {
  guard qr_payload("退换", 0) is Some((version, words)) else {
    fail("expected version 1 UTF-8 QR payload")
  }
  assert_eq(version, 1)
  // Mode 0111 (ECI) + designator 00011010 (26) + mode 0100 (Byte) + count 6.
  assert_eq(words[0], 0x71)
  assert_eq(words[1], 0xA4)
  assert_eq(words[2], 6)
  let svg = ReceiptBuilder::new(Mm58)
    .qrcode("https://example.com/退换货")
    .build()
    .render_svg()
  assert_true(svg.contains("class=\"qr-module\""))
}

///|
test "high-version QR symbols interleave uneven blocks and emit version 7+ / 32 matrices" {
  let v7_svg = ReceiptBuilder::new(Mm80)
    .qrcode(repeat_char('a', 60), ec=H)
    .build()
    .render_svg()
  // Version 7 is 45x45 modules plus 4-module quiet zones on each side (53x53).
  assert_true(v7_svg.contains("viewBox=\"0 0 53 53\""))
  let v32_svg = ReceiptBuilder::new(Mm80)
    .qrcode(repeat_char('a', 1500), ec=M)
    .build()
    .render_svg()
  // Version 32 is 145x145 modules plus quiet zones (153x153).
  assert_true(v32_svg.contains("viewBox=\"0 0 153 153\""))
}
