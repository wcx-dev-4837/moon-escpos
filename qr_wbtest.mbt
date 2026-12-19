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
