///|
fn count_occurrences(s : String, needle : String) -> Int32 {
  let sc = s.to_array()
  let nc = needle.to_array()
  if nc.length() == 0 || sc.length() < nc.length() {
    return 0
  }
  let mut count = 0
  for i in 0..<=(sc.length() - nc.length()) {
    let mut matched = true
    for j in 0..<nc.length() {
      if sc[i + j] != nc[j] {
        matched = false
        break
      }
    }
    if matched {
      count += 1
    }
  }
  count
}

///|
fn assert_framed_width(text : String, cols : Int32) -> Unit raise {
  for line in wrap_by_width(text, 100000) {
    if display_width(line) > 0 {
      assert_eq(display_width(line), cols + 4)
    }
  }
}

///|
test "ascii_art black cells and scale upscaling" {
  let bmp = MonoBitmap::from_ascii_art(["#.", ".@"], scale=2)
  assert_eq(bmp.width, 4)
  assert_eq(bmp.height, 4)
  assert_true(bmp.get_pixel(0, 0))
  assert_true(bmp.get_pixel(1, 1))
  assert_true(!bmp.get_pixel(2, 0))
  assert_true(bmp.get_pixel(2, 2))
  assert_true(bmp.get_pixel(3, 3))
  assert_true(!bmp.get_pixel(0, 3))
  assert_eq(bytes_to_hex(bmp.data), "C0 C0 30 30")
}

///|
test "ascii_art alternate black glyphs star and one" {
  let bmp = MonoBitmap::from_ascii_art(["*1x0"])
  assert_eq(bmp.width, 4)
  assert_eq(bmp.height, 1)
  assert_true(bmp.get_pixel(0, 0))
  assert_true(bmp.get_pixel(1, 0))
  assert_true(!bmp.get_pixel(2, 0))
  assert_true(!bmp.get_pixel(3, 0))
}

///|
test "ascii_art empty input yields 1x1 white bitmap" {
  let bmp = MonoBitmap::from_ascii_art([][:])
  assert_eq(bmp.width, 1)
  assert_eq(bmp.height, 1)
  assert_true(!bmp.get_pixel(0, 0))
  assert_eq(bytes_to_hex(bmp.data), "00")
}

///|
test "ascii_art scale clamped to 1..=8" {
  let tiny = MonoBitmap::from_ascii_art(["#"], scale=0)
  assert_eq(tiny.width, 1)
  assert_eq(tiny.height, 1)
  let huge = MonoBitmap::from_ascii_art(["#"], scale=99)
  assert_eq(huge.width, 8)
  assert_eq(huge.height, 8)
}

///|
test "ascii_art ragged rows pad to max width" {
  let bmp = MonoBitmap::from_ascii_art(["###", "#"])
  assert_eq(bmp.width, 3)
  assert_eq(bmp.height, 2)
  assert_true(bmp.get_pixel(2, 0))
  assert_true(!bmp.get_pixel(2, 1))
  assert_true(!bmp.get_pixel(1, 1))
  assert_eq(bytes_to_hex(bmp.data), "E0 80")
}

///|
test "pbm p1 parses spaced digits with comments" {
  let text =
    #|P1
    #|# a comment line
    #|3 2 # trailing comment
    #|1 0 1
    #|0 1 0
  let bmp = MonoBitmap::from_pbm(text)
  assert_eq(bmp.width, 3)
  assert_eq(bmp.height, 2)
  assert_true(bmp.get_pixel(0, 0))
  assert_true(!bmp.get_pixel(1, 0))
  assert_true(bmp.get_pixel(2, 0))
  assert_true(!bmp.get_pixel(0, 1))
  assert_true(bmp.get_pixel(1, 1))
  assert_eq(bytes_to_hex(bmp.data), "A0 40")
}

///|
test "pbm p1 contiguous digits non-byte-aligned width pads rows" {
  let bmp = MonoBitmap::from_pbm("P1 5 2 1010101010")
  assert_eq(bmp.width, 5)
  assert_eq(bmp.height, 2)
  assert_eq(bmp.width_bytes(), 1)
  assert_eq(bytes_to_hex(bmp.data), "A8 50")
  assert_true(bmp.get_pixel(4, 0))
  assert_true(!bmp.get_pixel(4, 1))
  assert_true(bmp.get_pixel(3, 1))
}

///|
test "from_packed_bytes validates dimensions and byte count" {
  let ok = MonoBitmap::from_packed_bytes(9, 2, b"\xFF\x80\x00\x00")
  assert_eq(ok.width_bytes(), 2)
  assert_true(ok.get_pixel(8, 0))
  assert_true(!ok.get_pixel(0, 1))
  let bad_cases : Array[(Int32, Int32, Bytes)] = [
    (0, 1, b"\x00"),
    (8, 1, b""),
    (9, 2, b"\xFF"),
  ]
  for (w, h, data) in bad_cases {
    let raised = try MonoBitmap::from_packed_bytes(w, h, data) catch {
      InvalidBitmap(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "bitmap byte and pixel counts do not overflow" {
  let invalid = try MonoBitmap::from_packed_bytes(524288, 65536, b"") catch {
    InvalidBitmap(_) => true
  } noraise {
    _ => false
  }
  assert_true(invalid)
  for bad in ["P1 65536 65536 1", "P1 4294967297 1 1", "P1 1 4294967297 1"] {
    let raised = try MonoBitmap::from_pbm(bad) catch {
      InvalidBitmap(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "PBM comments end at CR as well as LF" {
  assert_eq(MonoBitmap::from_pbm("P1\r# logo\r2 1\r10").data, b"\x80")
}

///|
test "pbm invalid inputs raise InvalidBitmap" {
  for
    bad in [
      "", "P2 2 2 1010", "P1 x 2 1010", "P1 2 y 1010", "P1 0 2 10", "P1 2 2 101",
      "P1 2 2 1020", "P1 2 2 10101", "P1 2 1 10GARBAGE",
    ] {
    let raised = try MonoBitmap::from_pbm(bad) catch {
      InvalidBitmap(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "pbm p1 comment between magic and dimensions" {
  let bmp = MonoBitmap::from_pbm("P1\n# created by test\n2 2\n10\n01")
  assert_eq(bmp.width, 2)
  assert_eq(bmp.height, 2)
  assert_true(bmp.get_pixel(0, 0))
  assert_true(!bmp.get_pixel(1, 0))
  assert_true(!bmp.get_pixel(0, 1))
  assert_true(bmp.get_pixel(1, 1))
  assert_eq(bytes_to_hex(bmp.data), "80 40")
}

///|
test "apparel_brand_logo dimensions pixels and scale" {
  let logo = apparel_brand_logo()
  assert_eq(logo.width, 32)
  assert_eq(logo.height, 24)
  assert_eq(logo.width_bytes(), 4)
  assert_eq(logo.data.length(), 96)
  assert_true(logo.get_pixel(4, 0))
  assert_true(!logo.get_pixel(0, 0))
  assert_true(logo.get_pixel(0, 4))
  let big = apparel_brand_logo(scale=3)
  assert_eq(big.width, 48)
  assert_eq(big.height, 36)
}

///|
test "apparel_brand_logo equals ascii art of same scale" {
  for s in [1, 2, 4] {
    assert_eq(
      apparel_brand_logo(scale=s),
      MonoBitmap::from_ascii_art(
        [
          "..#####.........", ".###............", "###.............", "###......##.....",
          "###.....#..#....", "###........#....", "###.......#.....", ".###.....#......",
          "..#####.#####...", ".......#.....#..", "......#########.", "................",
        ],
        scale=s,
      ),
    )
  }
}

///|
test "esc p pulse drawer hex encoding both pins" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(pin=Pin2, on_ms=100, off_ms=200)
    .pulse_drawer(pin=Pin5, on_ms=50, off_ms=100)
    .build()
  assert_eq(
    bytes_to_hex(receipt.encode_escpos()),
    "1B 40 1B 70 00 32 64 1B 70 01 19 32",
  )
}

///|
test "esc p pulse drawer clamps on off times to wire range" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(on_ms=0, off_ms=9999)
    .build()
  // builder clamps ms to 2..=510 -> wire units 1..=255
  assert_eq(bytes_to_hex(receipt.encode_escpos()), "1B 40 1B 70 00 01 FF")
}

///|
test "drawer previews show the encoded two-millisecond steps without rewriting odd inputs" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(pin=Pin5, on_ms=101, off_ms=201)
    .build()
  let bytes = receipt.encode_escpos_checked()
  assert_eq(bytes_to_hex(bytes), "1B 40 1B 70 01 32 64")
  assert_eq(inspect_escpos(bytes), [EvInit, EvPulseDrawer(Pin5, 100, 200)])
  let label = "[CASH DRAWER: Pin5 100ms/200ms]"
  assert_true(receipt.render_text().contains(label))
  assert_true(receipt.render_svg().contains(label))
  assert_eq(receipt.operations(), [Init, PulseDrawer(Pin5, 101, 201)])
}

///|
test "drawer captions clamp raw JSON timings and retain exact even limits" {
  for
    (on_ms, off_ms, label, wire) in [
      (-1, 999, "2ms/510ms", "1B 70 00 01 FF"),
      (510, 2, "510ms/2ms", "1B 70 00 FF 01"),
      (3, 509, "2ms/508ms", "1B 70 00 01 FE"),
    ] {
    let raw : Receipt = {
      paper: Mm58,
      ops: [PulseDrawer(Pin2, on_ms, off_ms)],
    }
    let receipt = receipt_from_json_string(raw.to_json_string())
    assert_eq(bytes_to_hex(receipt.encode_escpos_checked()), wire)
    assert_true(receipt.render_text().contains(label))
    assert_true(receipt.render_svg().contains(label))
    assert_eq(receipt, raw)
  }
}

///|
test "esc b beep hex encoding and clamping" {
  let receipt = ReceiptBuilder::new(Mm80).beep(count=2, duration_unit=3).build()
  assert_eq(bytes_to_hex(receipt.encode_escpos()), "1B 40 1B 42 02 03")
  let clamped = ReceiptBuilder::new(Mm80)
    .beep(count=99, duration_unit=0)
    .build()
  assert_eq(bytes_to_hex(clamped.encode_escpos()), "1B 40 1B 42 09 01")
}

///|
test "gs v 0 raster header little endian plus payload" {
  let bmp = MonoBitmap::from_ascii_art(["##", ".."])
  let receipt = ReceiptBuilder::new(Mm80)
    .raster_image(bmp, mode=Quadruple)
    .build()
  assert_eq(
    bytes_to_hex(receipt.encode_escpos()),
    "1B 40 1D 76 30 03 01 00 02 00 C0 00",
  )
}

///|
test "gs v 0 raster mode byte for all four scaling modes" {
  let bmp = MonoBitmap::from_ascii_art(["#"])
  let cases : Array[(RasterMode, String)] = [
    (Normal, "00"),
    (DoubleWidth, "01"),
    (DoubleHeight, "02"),
    (Quadruple, "03"),
  ]
  for (mode, m_hex) in cases {
    let receipt = ReceiptBuilder::new(Mm80).raster_image(bmp, mode~).build()
    assert_eq(
      bytes_to_hex(receipt.encode_escpos()),
      "1B 40 1D 76 30 \{m_hex} 01 00 01 00 80",
    )
  }
}

///|
test "inspect_escpos roundtrips pulse drawer events" {
  let receipt = ReceiptBuilder::new(Mm80).pulse_drawer().build()
  let events = inspect_escpos(receipt.encode_escpos())
  assert_eq(events, [EvInit, EvPulseDrawer(Pin2, 100, 200)])
}

///|
test "inspect_escpos roundtrips pin5 pulse drawer event" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(pin=Pin5, on_ms=120, off_ms=240)
    .build()
  let events = inspect_escpos(receipt.encode_escpos())
  assert_eq(events, [EvInit, EvPulseDrawer(Pin5, 120, 240)])
}

///|
test "inspect_escpos roundtrips beep event" {
  let receipt = ReceiptBuilder::new(Mm80).beep(count=3, duration_unit=4).build()
  let events = inspect_escpos(receipt.encode_escpos())
  assert_eq(events, [EvInit, EvBeep(3, 4)])
}

///|
test "inspect_escpos roundtrips raster image event" {
  let bmp = MonoBitmap::from_ascii_art(["#.#", ".#."], scale=2)
  let receipt = ReceiptBuilder::new(Mm80)
    .raster_image(bmp, mode=DoubleHeight)
    .build()
  let events = inspect_escpos(receipt.encode_escpos())
  assert_eq(events.length(), 2)
  match events[1] {
    EvRasterImage(mode, wb, h, raw) => {
      assert_eq(mode, DoubleHeight)
      assert_eq(wb, bmp.width_bytes())
      assert_eq(h, bmp.height)
      assert_eq(raw, bmp.data)
    }
    _ => assert_true(false)
  }
}

///|
test "inspect_escpos full peripheral stream event sequence" {
  let receipt = build_apparel_receipt(
    default_demo_order(),
    with_logo=true,
    open_drawer=true,
    beep_on_print=true,
  )
  let events = inspect_escpos(receipt.encode_escpos())
  assert_eq(events[0], EvInit)
  assert_eq(events[1], EvAlign(Center))
  match events[2] {
    EvRasterImage(mode, wb, h, _) => {
      assert_eq(mode, Normal)
      assert_eq(wb, 4)
      assert_eq(h, 24)
    }
    _ => assert_true(false)
  }
  assert_eq(events[events.length() - 3], EvCut(Partial))
  assert_eq(events[events.length() - 2], EvPulseDrawer(Pin2, 100, 200))
  assert_eq(events.last(), Some(EvBeep(2, 2)))
}

///|
test "disassemble_escpos readable peripheral log lines" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(pin=Pin5, on_ms=60, off_ms=120)
    .beep(count=3, duration_unit=1)
    .raster_image(MonoBitmap::from_ascii_art(["#"]))
    .build()
  let log = disassemble_escpos(receipt.encode_escpos())
  assert_true(log.contains("PULSE_DRAWER Pin5 on=60ms off=120ms\n"))
  assert_true(log.contains("BEEP count=3 duration=1\n"))
  assert_true(log.contains("RASTER Normal 8x1 (1 bytes)\n"))
}

///|
test "inspect_escpos logo raster payload matches packed bytes" {
  let logo = apparel_brand_logo()
  let receipt = ReceiptBuilder::new(Mm80).raster_image(logo).build()
  let events = inspect_escpos(receipt.encode_escpos())
  match events[1] {
    EvRasterImage(Normal, wb, h, raw) => {
      assert_eq(wb, 4)
      assert_eq(h, 24)
      assert_eq(raw.length(), 96)
      assert_eq(raw, logo.data)
    }
    _ => assert_true(false)
  }
}

///|
test "render_text pulse drawer centered wrapped caption exact width" {
  let receipt = ReceiptBuilder::new(Custom(16)).pulse_drawer().build()
  let text = render_text(receipt)
  assert_true(text.contains("[CASH DRAWER:"))
  assert_true(text.contains("100ms/200ms]"))
  assert_framed_width(text, 16)
  let wide = ReceiptBuilder::new(Mm80).pulse_drawer().build()
  let lines = wrap_by_width(render_text(wide), 100000)
  assert_eq(
    lines[1],
    "| " + pad_text("[CASH DRAWER: Pin2 100ms/200ms]", 48, Center) + " |",
  )
}

///|
test "render_text pin5 drawer caption shows pin and times" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(pin=Pin5, on_ms=60, off_ms=120)
    .build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(
    lines[1],
    "| " + pad_text("[CASH DRAWER: Pin5 60ms/120ms]", 48, Center) + " |",
  )
}

///|
test "render_text beep centered wrapped caption exact width" {
  let receipt = ReceiptBuilder::new(Custom(16))
    .beep(count=3, duration_unit=4)
    .build()
  let text = render_text(receipt)
  assert_true(text.contains("[BEEP:"))
  assert_true(text.contains("4)]"))
  assert_framed_width(text, 16)
  let wide = ReceiptBuilder::new(Mm80).beep().build()
  let lines = wrap_by_width(render_text(wide), 100000)
  assert_eq(lines[1], "| " + pad_text("[BEEP: 2x (unit 2)]", 48, Center) + " |")
}

///|
test "render_text raster half blocks all four pixel combinations" {
  let bmp = MonoBitmap::from_ascii_art(["#.", ".#", "#.", "#."])
  let receipt = ReceiptBuilder::new(Mm80).raster_image(bmp).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| ▀▄" + repeat_char(' ', 46) + " |")
  assert_eq(lines[2], "| █ " + repeat_char(' ', 46) + " |")
  assert_framed_width(render_text(receipt), 48)
}

///|
test "render_text single row raster upper half only" {
  let bmp = MonoBitmap::from_ascii_art(["#."])
  let receipt = ReceiptBuilder::new(Mm58).raster_image(bmp).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| ▀ " + repeat_char(' ', 30) + " |")
  assert_framed_width(render_text(receipt), 32)
}

///|
test "render_text raster wider than paper horizontally sampled to cols" {
  let art : Array[String] = []
  for _ in 0..<4 {
    art.push(repeat_char('#', 64))
  }
  let bmp = MonoBitmap::from_ascii_art(art[:])
  assert_eq(bmp.width, 64)
  let receipt = ReceiptBuilder::new(Mm58).raster_image(bmp).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + repeat_char('█', 32) + " |")
  assert_eq(lines[2], "| " + repeat_char('█', 32) + " |")
  assert_framed_width(render_text(receipt), 32)
}

///|
test "render_text raster sampling preserves alternating pattern shape" {
  let bmp = MonoBitmap::from_ascii_art(["#.#.#.#.", ".#.#.#.#"])
  let receipt = ReceiptBuilder::new(Custom(16))
    .center()
    .raster_image(bmp)
    .build()
  let text = render_text(receipt)
  assert_framed_width(text, 16)
  let lines = wrap_by_width(text, 100000)
  // 8 sampled columns of alternating half blocks, centered in 16 cols
  assert_eq(display_width(lines[1]), 20)
  assert_true(lines[1].contains("▀") || lines[1].contains("▄"))
}

///|
test "render_text raster exactly cols wide is not resampled" {
  let bmp = MonoBitmap::from_ascii_art([repeat_char('#', 32)])
  let receipt = ReceiptBuilder::new(Mm58).raster_image(bmp).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + repeat_char('▀', 32) + " |")
}

///|
test "render_text raster odd height and alignment framing" {
  let bmp = MonoBitmap::from_ascii_art(["#", ".", "#"])
  let receipt = ReceiptBuilder::new(Mm58).right().raster_image(bmp).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + repeat_char(' ', 31) + "▀ |")
  assert_eq(lines[2], "| " + repeat_char(' ', 31) + "▀ |")
  assert_framed_width(render_text(receipt), 32)
}

///|
test "render_text brand logo preview keeps exact frame width on both papers" {
  for paper in [PaperWidth::Mm58, Mm80] {
    let receipt = ReceiptBuilder::new(paper)
      .center()
      .raster_image(apparel_brand_logo())
      .pulse_drawer()
      .beep()
      .build()
    assert_framed_width(render_text(receipt), receipt.columns())
  }
}

///|
test "render_text peripheral ops after cut keep frame closed" {
  let receipt = ReceiptBuilder::new(Mm58)
    .text_line("x")
    .cut(Partial)
    .pulse_drawer()
    .beep()
    .build()
  let text = render_text(receipt)
  assert_framed_width(text, 32)
  let lines = wrap_by_width(text, 100000)
  assert_eq(
    lines[lines.length() - 3],
    "| " + pad_text("[BEEP: 2x (unit 2)]", 32, Center) + " |",
  )
}

///|
test "render_text raster narrower than cols keeps native width left aligned" {
  let bmp = MonoBitmap::from_ascii_art(["#.", ".#"])
  let receipt = ReceiptBuilder::new(Custom(20)).raster_image(bmp).build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| ▀▄" + repeat_char(' ', 18) + " |")
  assert_framed_width(render_text(receipt), 20)
}

///|
test "render_svg raster run length merging coalesces black spans" {
  let bmp = MonoBitmap::from_ascii_art(["####", "#..#", "...."])
  let receipt = ReceiptBuilder::new(Mm80).raster_image(bmp).build()
  let svg = render_svg(receipt)
  // row 0: one span of 4 dots; row 1: two single-dot spans; row 2: none
  assert_eq(count_occurrences(svg, "class=\"raster-dot\""), 3)
  assert_true(svg.contains("width=\"8\" height=\"2\" fill=\"#1A1A1A\""))
  assert_eq(
    count_occurrences(svg, "width=\"2\" height=\"2\" fill=\"#1A1A1A\""),
    2,
  )
}

///|
test "render_svg raster honors left center right alignment" {
  let bmp = MonoBitmap::from_ascii_art(["#"])
  let img_w = bmp.width * 2
  let cases : Array[(Align, Int32)] = [
    (Left, 16),
    (Center, 16 + (384 - img_w) / 2),
    (Right, 16 + 384 - img_w),
  ]
  for (a, expected_x) in cases {
    let receipt = ReceiptBuilder::new(Mm80).align(a).raster_image(bmp).build()
    let svg = render_svg(receipt)
    assert_true(svg.contains("class=\"raster-dot\" x=\"\{expected_x}\""))
  }
}

///|
test "render_svg raster scaling modes enlarge merged spans" {
  let bmp = MonoBitmap::from_ascii_art(["##"])
  let normal = render_svg(ReceiptBuilder::new(Mm80).raster_image(bmp).build())
  assert_true(normal.contains("width=\"4\" height=\"2\" fill=\"#1A1A1A\""))
  let quad = render_svg(
    ReceiptBuilder::new(Mm80).raster_image(bmp, mode=Quadruple).build(),
  )
  assert_true(quad.contains("width=\"8\" height=\"4\" fill=\"#1A1A1A\""))
}

///|
test "render_svg run length merging keeps gaps as separate spans" {
  let bmp = MonoBitmap::from_ascii_art(["#.#.#"])
  let svg = render_svg(ReceiptBuilder::new(Mm80).raster_image(bmp).build())
  assert_eq(count_occurrences(svg, "class=\"raster-dot\""), 3)
  assert_eq(
    count_occurrences(svg, "width=\"2\" height=\"2\" fill=\"#1A1A1A\""),
    3,
  )
}

///|
test "render_svg all white raster emits no dots but keeps text" {
  let bmp = MonoBitmap::from_ascii_art(["....", "...."])
  let svg = render_svg(
    ReceiptBuilder::new(Mm80).raster_image(bmp).text_line("X").build(),
  )
  assert_eq(count_occurrences(svg, "class=\"raster-dot\""), 0)
  assert_true(svg.contains(">X</text>"))
}

///|
test "render_svg caption badges for drawer and beep" {
  let receipt = ReceiptBuilder::new(Mm80).pulse_drawer().beep().build()
  let svg = render_svg(receipt)
  assert_eq(count_occurrences(svg, "class=\"caption-badge\""), 2)
  assert_true(svg.contains("[CASH DRAWER: Pin2 100ms/200ms]"))
  assert_true(svg.contains("[BEEP: 2x (unit 2)]"))
  assert_true(svg.contains("rx=\"4\""))
}

///|
test "render_svg with logo apparel receipt deterministic and well formed" {
  let receipt = build_apparel_receipt(
    default_demo_order(),
    with_logo=true,
    open_drawer=true,
    beep_on_print=true,
  )
  let svg = render_svg(receipt)
  assert_true(svg.has_prefix("<svg"))
  assert_true(svg.has_suffix("</svg>"))
  assert_eq(svg, render_svg(receipt))
  assert_true(svg.contains("class=\"raster-dot\""))
  assert_eq(count_occurrences(svg, "class=\"caption-badge\""), 2)
}

///|
test "render_svg badge count scales with peripheral ops" {
  let none = render_svg(build_apparel_receipt(default_demo_order()))
  assert_eq(count_occurrences(none, "class=\"caption-badge\""), 0)
  let cash = render_svg(
    build_apparel_receipt({ ..default_demo_order(), payment_method: "现金", }),
  )
  assert_eq(count_occurrences(cash, "class=\"caption-badge\""), 1)
}

///|
test "render_svg badges centered within paper width" {
  let receipt = ReceiptBuilder::new(Mm80).beep().build()
  let svg = render_svg(receipt)
  let text = "[BEEP: 2x (unit 2)]"
  let badge_w = display_width(text) * 8 + 16
  let expected_x = 16 + (384 - badge_w) / 2
  assert_true(svg.contains("class=\"caption-badge\" x=\"\{expected_x}\""))
}

///|
test "render_svg raster after right align text stays right aligned" {
  let bmp = MonoBitmap::from_ascii_art(["##"])
  let receipt = ReceiptBuilder::new(Mm80)
    .right()
    .text_line("R")
    .raster_image(bmp)
    .build()
  let svg = render_svg(receipt)
  let img_w = 2 * 2
  assert_true(svg.contains("class=\"raster-dot\" x=\"\{16 + 384 - img_w}\""))
}

///|
test "render_svg reset style returns raster to left alignment" {
  let bmp = MonoBitmap::from_ascii_art(["#"])
  let receipt = ReceiptBuilder::new(Mm80)
    .right()
    .reset_style()
    .raster_image(bmp)
    .build()
  let svg = render_svg(receipt)
  assert_true(svg.contains("class=\"raster-dot\" x=\"16\""))
}

///|
test "render_svg double width mode widens span but not height" {
  let bmp = MonoBitmap::from_ascii_art(["###"])
  let svg = render_svg(
    ReceiptBuilder::new(Mm80).raster_image(bmp, mode=DoubleWidth).build(),
  )
  assert_true(svg.contains("width=\"12\" height=\"2\" fill=\"#1A1A1A\""))
  let tall = render_svg(
    ReceiptBuilder::new(Mm80).raster_image(bmp, mode=DoubleHeight).build(),
  )
  assert_true(tall.contains("width=\"6\" height=\"4\" fill=\"#1A1A1A\""))
}

///|
test "render_svg logo merged spans fewer than pixel count" {
  let logo = apparel_brand_logo()
  let mut black = 0
  for py in 0..<logo.height {
    for px in 0..<logo.width {
      if logo.get_pixel(px, py) {
        black += 1
      }
    }
  }
  let svg = render_svg(ReceiptBuilder::new(Mm80).raster_image(logo).build())
  let spans = count_occurrences(svg, "class=\"raster-dot\"")
  assert_true(spans > 0)
  assert_true(spans < black)
}

///|
test "render_svg full row raster is single span per row" {
  let bmp = MonoBitmap::from_ascii_art([
    repeat_char('#', 16),
    repeat_char('#', 16),
  ])
  let svg = render_svg(ReceiptBuilder::new(Mm80).raster_image(bmp).build())
  assert_eq(count_occurrences(svg, "class=\"raster-dot\""), 2)
  assert_eq(
    count_occurrences(svg, "width=\"32\" height=\"2\" fill=\"#1A1A1A\""),
    2,
  )
}

///|
fn roundtrip_new_op(op : ReceiptOp) -> Unit raise {
  let receipt : Receipt = { paper: Mm80, ops: [Init, op], }
  assert_eq(receipt_from_json(receipt_to_json(receipt)), receipt)
  assert_eq(receipt_from_json_string(receipt_to_json_string(receipt)), receipt)
}

///|
test "json roundtrip pulse drawer both pins" {
  roundtrip_new_op(PulseDrawer(Pin2, 100, 200))
  roundtrip_new_op(PulseDrawer(Pin5, 2, 510))
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer(pin=Pin5, on_ms=100, off_ms=200)
    .build()
  assert_true(receipt.to_json_string().contains("\"op\": \"pulse_drawer\""))
  assert_true(receipt.to_json_string().contains("\"pin\": 5"))
}

///|
test "json roundtrip beep" {
  roundtrip_new_op(Beep(1, 1))
  roundtrip_new_op(Beep(9, 9))
  let receipt = ReceiptBuilder::new(Mm80).beep(count=2, duration_unit=3).build()
  assert_true(receipt.to_json_string().contains("\"op\": \"beep\""))
  assert_true(receipt.to_json_string().contains("\"count\": 2"))
  assert_true(receipt.to_json_string().contains("\"duration\": 3"))
}

///|
test "json roundtrip raster image all modes lossless pixels" {
  let bmp = apparel_brand_logo(scale=1)
  for mode in [RasterMode::Normal, DoubleWidth, DoubleHeight, Quadruple] {
    roundtrip_new_op(RasterImage(bmp, mode))
  }
  let odd = MonoBitmap::from_ascii_art(["#.#", ".#."])
  roundtrip_new_op(RasterImage(odd, Normal))
}

///|
test "json unsupported op tag no longer emitted for peripherals" {
  let receipt = ReceiptBuilder::new(Mm80)
    .pulse_drawer()
    .beep()
    .raster_image(apparel_brand_logo())
    .build()
  let s = receipt.to_json_string()
  assert_true(!s.contains("unsupported"))
  assert_true(s.contains("\"op\": \"pulse_drawer\""))
  assert_true(s.contains("\"op\": \"beep\""))
  assert_true(s.contains("\"op\": \"raster_image\""))
}

///|
test "json beep missing duration field raises InvalidReceiptJson" {
  let raw =
    #|{"version":1,"paper":{"kind":"mm80"},"ops":[{"op":"beep","count":2}]}
  let raised = try receipt_from_json_string(raw) catch {
    InvalidReceiptJson(_) => true
  } noraise {
    _ => false
  }
  assert_true(raised)
}

///|
test "json raster data_hex lowercase accepted and normalized" {
  let raw =
    #|{"version":1,"paper":{"kind":"mm80"},"ops":[{"op":"raster_image","mode":"normal","width":8,"height":1,"data_hex":"a5"}]}
  let receipt = receipt_from_json_string(raw)
  match receipt.operations()[0] {
    RasterImage(bmp, mode) => {
      assert_eq(mode, Normal)
      assert_eq(bytes_to_hex(bmp.data), "A5")
    }
    _ => assert_true(false)
  }
  assert_eq(receipt_from_json_string(receipt.to_json_string()), receipt)
}

///|
test "json raster image encodes mode width height and data_hex fields" {
  let bmp = MonoBitmap::from_ascii_art(["#"])
  let receipt = ReceiptBuilder::new(Mm58)
    .raster_image(bmp, mode=DoubleWidth)
    .build()
  let s = receipt.to_json_string()
  assert_true(s.contains("\"op\": \"raster_image\""))
  assert_true(s.contains("\"mode\": \"double_width\""))
  assert_true(s.contains("\"width\": 1"))
  assert_true(s.contains("\"height\": 1"))
  assert_true(s.contains("\"data_hex\": \"80\""))
}

///|
test "hex_to_bytes decodes dumps and rejects malformed tokens" {
  assert_eq(hex_to_bytes("1B 40"), b"\x1B\x40")
  assert_eq(hex_to_bytes("ff a0 0F"), b"\xFF\xA0\x0F")
  assert_eq(hex_to_bytes(""), b"")
  for bad in ["1", "GG", "1B4", "1B 4"] {
    let raised = try hex_to_bytes(bad) catch {
      InvalidReceiptJson(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "hex_to_bytes inverse of bytes_to_hex for logo data" {
  let bmp = apparel_brand_logo()
  assert_eq(hex_to_bytes(bytes_to_hex(bmp.data)), bmp.data)
}

///|
test "hex_to_bytes tolerates empty tokens from repeated spaces" {
  assert_eq(hex_to_bytes("1B  40"), b"\x1B\x40")
  assert_eq(hex_to_bytes(" 00 "), b"\x00")
}

///|
test "json raster decode validates dimensions and hex data" {
  for
    raw in [
      "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"raster_image\",\"mode\":\"normal\",\"width\":8,\"height\":2,\"data_hex\":\"FF\"}]}",
      "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"raster_image\",\"mode\":\"normal\",\"width\":0,\"height\":2,\"data_hex\":\"FF FF\"}]}",
      "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"raster_image\",\"mode\":\"normal\",\"width\":8,\"height\":1,\"data_hex\":\"ZZ\"}]}",
      "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"raster_image\",\"mode\":\"giant\",\"width\":8,\"height\":1,\"data_hex\":\"FF\"}]}",
      "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"pulse_drawer\",\"pin\":3,\"on_ms\":100,\"off_ms\":200}]}",
    ] {
    let raised = try receipt_from_json_string(raw) catch {
      InvalidReceiptJson(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "json full peripheral apparel receipt roundtrip preserves bytes and previews" {
  let receipt = build_apparel_receipt(
    { ..default_demo_order(), payment_method: "现金", },
    paper=Mm58,
    with_logo=true,
    beep_on_print=true,
  )
  let decoded = receipt_from_json_string(receipt.to_json_string())
  assert_eq(decoded, receipt)
  assert_eq(decoded.encode_escpos(), receipt.encode_escpos())
  assert_eq(decoded.render_text(), receipt.render_text())
  assert_eq(decoded.render_svg(), receipt.render_svg())
}

///|
test "json raster non byte aligned width roundtrips exactly" {
  for w in [1, 3, 7, 9, 15] {
    let art = [repeat_char('#', w), repeat_char('.', w)]
    let bmp = MonoBitmap::from_ascii_art(art[:])
    roundtrip_new_op(RasterImage(bmp, Normal))
  }
}

///|
test "json pulse drawer extreme clamped values roundtrip" {
  roundtrip_new_op(PulseDrawer(Pin2, 2, 2))
  roundtrip_new_op(PulseDrawer(Pin5, 510, 510))
  roundtrip_new_op(Beep(1, 9))
}

///|
test "json raster mode strings map to all variants" {
  let cases : Array[(String, RasterMode)] = [
    ("normal", Normal),
    ("double_width", DoubleWidth),
    ("double_height", DoubleHeight),
    ("quadruple", Quadruple),
  ]
  for (tag, mode) in cases {
    let raw = "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"raster_image\",\"mode\":\"\{tag}\",\"width\":8,\"height\":1,\"data_hex\":\"FF\"}]}"
    let receipt = receipt_from_json_string(raw)
    match receipt.operations()[0] {
      RasterImage(_, m) => assert_eq(m, mode)
      _ => assert_true(false)
    }
  }
}

///|
test "json drawer pin numeric values decode to pins" {
  let pin_cases : Array[(Int32, DrawerPin)] = [(2, Pin2), (5, Pin5)]
  for (pin_num, pin) in pin_cases {
    let raw = "{\"version\":1,\"paper\":{\"kind\":\"mm80\"},\"ops\":[{\"op\":\"pulse_drawer\",\"pin\":\{pin_num},\"on_ms\":100,\"off_ms\":200}]}"
    let receipt = receipt_from_json_string(raw)
    assert_eq(receipt.operations()[0], PulseDrawer(pin, 100, 200))
  }
}

///|
test "json raster empty data_hex for positive dims raises" {
  let raw =
    #|{"version":1,"paper":{"kind":"mm80"},"ops":[{"op":"raster_image","mode":"normal","width":8,"height":1,"data_hex":""}]}
  let raised = try receipt_from_json_string(raw) catch {
    InvalidReceiptJson(_) => true
  } noraise {
    _ => false
  }
  assert_true(raised)
}

///|
test "json peripheral ops preserve order among other ops" {
  let receipt = ReceiptBuilder::new(Mm58)
    .text_line("A")
    .pulse_drawer()
    .text_line("B")
    .beep()
    .raster_image(MonoBitmap::from_ascii_art(["#"]))
    .cut(Full)
    .build()
  let decoded = receipt_from_json_string(receipt.to_json_string())
  assert_eq(decoded, receipt)
  assert_eq(decoded.operations().last(), Some(Cut(Full)))
}

///|
test "build_apparel_receipt with_logo emits centered raster above store name" {
  let order = default_demo_order()
  let plain = build_apparel_receipt(order)
  for op in plain.operations() {
    assert_true(!(op is RasterImage(_, _)))
  }
  let receipt = build_apparel_receipt(order, with_logo=true)
  let ops = receipt.operations()
  assert_eq(ops[0], Init)
  assert_eq(ops[1], SetAlign(Center))
  assert_eq(ops[2], RasterImage(apparel_brand_logo(scale=2), Normal))
  assert_eq(ops[3], SetBold(true))
  assert_framed_width(receipt.render_text(), 48)
}

///|
test "build_apparel_receipt with_logo on 58mm renders sampled logo" {
  let receipt = build_apparel_receipt(
    default_demo_order(),
    paper=Mm58,
    with_logo=true,
  )
  assert_eq(receipt.columns(), 32)
  let text = receipt.render_text()
  assert_framed_width(text, 32)
  assert_true(
    text.contains("█") || text.contains("▀") || text.contains("▄"),
  )
}

///|
test "build_apparel_receipt all peripherals encode decode identity" {
  let receipt = build_apparel_receipt(
    default_demo_order(),
    paper=Custom(40),
    with_logo=true,
    open_drawer=true,
    beep_on_print=true,
  )
  let bytes = receipt.encode_escpos()
  let events = inspect_escpos(bytes)
  let mut has_raster = false
  let mut has_pulse = false
  let mut has_beep = false
  for ev in events {
    match ev {
      EvRasterImage(_, _, _, _) => has_raster = true
      EvPulseDrawer(_, _, _) => has_pulse = true
      EvBeep(_, _) => has_beep = true
      _ => ()
    }
  }
  assert_true(has_raster)
  assert_true(has_pulse)
  assert_true(has_beep)
}

///|
test "build_apparel_receipt beep only does not add drawer or logo" {
  let receipt = build_apparel_receipt(default_demo_order(), beep_on_print=true)
  for op in receipt.operations() {
    assert_true(!(op is RasterImage(_, _)))
    assert_true(!(op is PulseDrawer(_, _, _)))
  }
  assert_eq(receipt.operations().last(), Some(Beep(2, 2)))
}

///|
test "build_apparel_receipt open_drawer flag kicks after cut" {
  let receipt = build_apparel_receipt(default_demo_order(), open_drawer=true)
  let ops = receipt.operations()
  assert_eq(ops[ops.length() - 2], Cut(Partial))
  assert_eq(ops.last(), Some(PulseDrawer(Pin2, 100, 200)))
}

///|
test "build_apparel_receipt cash payment auto opens drawer" {
  let order = { ..default_demo_order(), payment_method: "现金", }
  let receipt = build_apparel_receipt(order)
  assert_eq(receipt.operations().last(), Some(PulseDrawer(Pin2, 100, 200)))
  let wechat = build_apparel_receipt(default_demo_order())
  for op in wechat.operations() {
    assert_true(!(op is PulseDrawer(_, _, _)))
  }
}

///|
test "build_apparel_receipt explicit open_drawer with cash yields single pulse" {
  let order = { ..default_demo_order(), payment_method: "现金", }
  let receipt = build_apparel_receipt(order, open_drawer=true)
  let mut pulses = 0
  for op in receipt.operations() {
    if op is PulseDrawer(_, _, _) {
      pulses += 1
    }
  }
  assert_eq(pulses, 1)
}

///|
test "build_apparel_receipt non cash wechat alipay do not auto open" {
  for pay_method in ["微信支付", "支付宝", "银行卡"] {
    let receipt = build_apparel_receipt({
      ..default_demo_order(),
      payment_method: pay_method,
    })
    for op in receipt.operations() {
      assert_true(!(op is PulseDrawer(_, _, _)))
    }
  }
}

///|
test "build_apparel_receipt logo precedes store name text in stream" {
  let receipt = build_apparel_receipt(default_demo_order(), with_logo=true)
  let events = inspect_escpos(receipt.encode_escpos())
  let mut raster_idx = -1
  let mut store_idx = -1
  for i, ev in events {
    match ev {
      EvRasterImage(_, _, _, _) => if raster_idx < 0 { raster_idx = i }
      EvTextLine(line) =>
        if line.contains("MOON APPAREL") && store_idx < 0 {
          store_idx = i
        }
      _ => ()
    }
  }
  assert_true(raster_idx >= 0)
  assert_true(store_idx > raster_idx)
}

///|
test "build_apparel_receipt peripheral options independent of paper" {
  for paper in [PaperWidth::Mm58, Mm80, Custom(24)] {
    let receipt = build_apparel_receipt(
      default_demo_order(),
      paper~,
      with_logo=true,
      open_drawer=true,
      beep_on_print=true,
    )
    let ops = receipt.operations()
    assert_eq(ops[2], RasterImage(apparel_brand_logo(scale=2), Normal))
    assert_eq(ops[ops.length() - 2], PulseDrawer(Pin2, 100, 200))
    assert_eq(ops.last(), Some(Beep(2, 2)))
  }
}

///|
test "build_apparel_receipt cash with logo keeps totals intact" {
  let order = { ..default_demo_order(), payment_method: "现金", }
  let receipt = build_apparel_receipt(order, with_logo=true)
  let ops = receipt.operations()
  assert_true(ops.contains(KvLine("小计", "696.00")))
  assert_true(ops.contains(KvLine("实付金额 (现金)", "RMB 636.00")))
  assert_eq(ops.last(), Some(PulseDrawer(Pin2, 100, 200)))
}

///|
test "build_apparel_receipt open_drawer false wechat has no pulse even with beep" {
  let receipt = build_apparel_receipt(
    default_demo_order(),
    open_drawer=false,
    beep_on_print=true,
  )
  for op in receipt.operations() {
    assert_true(!(op is PulseDrawer(_, _, _)))
  }
  assert_eq(receipt.operations().last(), Some(Beep(2, 2)))
}

///|
test "build_apparel_receipt beep_on_print appends beep after cut" {
  let receipt = build_apparel_receipt(default_demo_order(), beep_on_print=true)
  let ops = receipt.operations()
  assert_eq(ops[ops.length() - 2], Cut(Partial))
  assert_eq(ops.last(), Some(Beep(2, 2)))
  let all = build_apparel_receipt(
    { ..default_demo_order(), payment_method: "现金", },
    with_logo=true,
    beep_on_print=true,
  )
  let ops_all = all.operations()
  assert_eq(ops_all[ops_all.length() - 2], PulseDrawer(Pin2, 100, 200))
  assert_eq(ops_all.last(), Some(Beep(2, 2)))
  assert_eq(receipt_from_json_string(all.to_json_string()), all)
}

///|
test "build_apparel_receipt defaults unchanged for plain wechat order" {
  let order = default_demo_order()
  let plain = build_apparel_receipt(order)
  let explicit = build_apparel_receipt(
    order,
    with_logo=false,
    open_drawer=false,
    beep_on_print=false,
  )
  assert_eq(plain, explicit)
  for op in plain.operations() {
    assert_true(!(op is RasterImage(_, _)))
    assert_true(!(op is PulseDrawer(_, _, _)))
    assert_true(!(op is Beep(_, _)))
  }
  assert_eq(plain.operations().last(), Some(Cut(Partial)))
}

///|
test "parse_cli_args peripheral flags default false and parse standalone" {
  let cfg = parse_cli_args([][:])
  assert_eq(cfg.with_logo, false)
  assert_eq(cfg.open_drawer, false)
  assert_eq(cfg.beep_on_print, false)
  let flags = parse_cli_args(["--logo", "--open-drawer", "--beep"][:])
  assert_eq(flags.with_logo, true)
  assert_eq(flags.open_drawer, true)
  assert_eq(flags.beep_on_print, true)
  let mixed = parse_cli_args(["--logo", "--paper", "58mm", "--beep"][:])
  assert_eq(mixed.paper, Mm58)
  assert_eq(mixed.with_logo, true)
  assert_eq(mixed.beep_on_print, true)
  assert_eq(mixed.open_drawer, false)
}

///|
test "cli_usage documents peripheral flags" {
  let usage = cli_usage()
  assert_true(usage.contains("--logo"))
  assert_true(usage.contains("--open-drawer"))
  assert_true(usage.contains("--beep"))
}

///|
test "parse_cli_args peripheral flags compose with valued flags and items" {
  let args = [
    "--paper", "58mm", "--logo", "--item", "羊毛大衣,驼色/M,1,899.00", "--beep",
    "--format", "hex",
  ]
  let cfg = parse_cli_args(args[:])
  assert_eq(cfg.paper, Mm58)
  assert_eq(cfg.format, HexOnly)
  assert_eq(cfg.with_logo, true)
  assert_eq(cfg.beep_on_print, true)
  assert_eq(cfg.open_drawer, false)
  assert_eq(cfg.order.items.length(), 1)
  assert_eq(cfg.order.items[0].name, "羊毛大衣")
}

///|
test "parse_cli_args repeated peripheral flags stay idempotent" {
  let cfg = parse_cli_args(["--logo", "--logo", "--beep", "--beep"][:])
  assert_eq(cfg.with_logo, true)
  assert_eq(cfg.beep_on_print, true)
  assert_eq(cfg.open_drawer, false)
}

///|
test "parse_cli_args --order-json with peripheral flags applies both" {
  let raw = order_to_json(default_demo_order()).stringify()
  let cfg = parse_cli_args(["--order-json", raw, "--logo", "--open-drawer"][:])
  assert_eq(cfg.order, default_demo_order())
  assert_eq(cfg.with_logo, true)
  assert_eq(cfg.open_drawer, true)
}

///|
test "parse_cli_args help flag combined with peripheral flags" {
  let cfg = parse_cli_args(["--logo", "--help", "--beep"][:])
  assert_eq(cfg.show_help, true)
  assert_eq(cfg.with_logo, true)
  assert_eq(cfg.beep_on_print, true)
}

///|
test "cli_usage new flag lines describe behavior" {
  let usage = cli_usage()
  assert_true(usage.contains("brand logo raster"))
  assert_true(usage.contains("cash drawer"))
  assert_true(usage.contains("confirmation beep"))
}

///|
test "render_text and render_svg agree on peripheral presence" {
  let receipt = ReceiptBuilder::new(Mm58)
    .raster_image(apparel_brand_logo())
    .pulse_drawer(pin=Pin5, on_ms=40, off_ms=80)
    .beep(count=1, duration_unit=5)
    .build()
  let text = receipt.render_text()
  let svg = receipt.render_svg()
  assert_true(text.contains("[CASH DRAWER: Pin5 40ms/80ms]"))
  assert_true(svg.contains("[CASH DRAWER: Pin5 40ms/80ms]"))
  assert_true(text.contains("[BEEP: 1x (unit 5)]"))
  assert_true(svg.contains("[BEEP: 1x (unit 5)]"))
  assert_framed_width(text, 32)
}

///|
test "render_text multiple rasters stack with exact widths" {
  let receipt = ReceiptBuilder::new(Custom(20))
    .raster_image(MonoBitmap::from_ascii_art(["##", ".."]))
    .left()
    .raster_image(MonoBitmap::from_ascii_art(["..", "##"]))
    .build()
  let text = render_text(receipt)
  assert_framed_width(text, 20)
  let lines = wrap_by_width(text, 100000)
  assert_eq(lines[1], "| ▀▀" + repeat_char(' ', 18) + " |")
  assert_eq(lines[2], "| ▄▄" + repeat_char(' ', 18) + " |")
}

///|
test "render_text raster center align pads both sides" {
  let bmp = MonoBitmap::from_ascii_art(["#"])
  let receipt = ReceiptBuilder::new(Custom(20))
    .center()
    .raster_image(bmp)
    .build()
  let lines = wrap_by_width(render_text(receipt), 100000)
  assert_eq(lines[1], "| " + pad_text("▀", 20, Center) + " |")
  assert_framed_width(render_text(receipt), 20)
}

///|
test "run_cli_args --logo renders raster in text and gs v 0 in hex" {
  let text = run_cli_args(["--logo", "--format", "text"][:])
  assert_true(
    text.contains("█") || text.contains("▀") || text.contains("▄"),
  )
  assert_framed_width(text, 48)
  let hex = run_cli_args(["--logo", "--format", "hex"][:])
  assert_true(hex.contains("1D 76 30 00 04 00 18 00"))
}

///|
test "run_cli_args --logo on 58mm keeps exact frame width" {
  let text = run_cli_args(["--logo", "--paper", "58mm", "--format", "text"][:])
  assert_framed_width(text, 32)
  assert_true(text.contains("MOON APPAREL"))
}

///|
test "run_cli_args cash payment with beep orders pulse before beep" {
  let hex = run_cli_args(
    ["--payment", "现金", "--beep", "--format", "hex"][:],
  )
  assert_true(hex.has_suffix("1B 70 00 32 64 1B 42 02 02"))
}

///|
test "run_cli_args --open-drawer and --beep emit esc p and esc b" {
  let hex = run_cli_args(["--open-drawer", "--beep", "--format", "hex"][:])
  assert_true(hex.contains("1B 70 00 32 64"))
  assert_true(hex.contains("1B 42 02 02"))
  let disasm = run_cli_args(
    ["--open-drawer", "--beep", "--format", "disasm"][:],
  )
  assert_true(disasm.contains("PULSE_DRAWER Pin2 on=100ms off=200ms"))
  assert_true(disasm.contains("BEEP count=2 duration=2"))
}

///|
test "run_cli_args text format shows drawer and beep captions" {
  let out = run_cli_args(["--open-drawer", "--beep", "--format", "text"][:])
  assert_true(out.contains("[CASH DRAWER: Pin2 100ms/200ms]"))
  assert_true(out.contains("[BEEP: 2x (unit 2)]"))
  assert_framed_width(out, 48)
}

///|
test "run_cli_args cash payment auto drawer without flag" {
  let hex = run_cli_args(["--payment", "现金", "--format", "hex"][:])
  assert_true(hex.contains("1B 70 00 32 64"))
  let plain = run_cli_args(["--format", "hex"][:])
  assert_true(!plain.contains("1B 70"))
  assert_true(!plain.contains("1B 42"))
}

///|
test "run_cli_args json format with peripherals roundtrips losslessly" {
  let out = run_cli_args(
    ["--logo", "--open-drawer", "--beep", "--format", "json"][:],
  )
  let receipt = receipt_from_json_string(out)
  let ops = receipt.operations()
  assert_eq(ops[2], RasterImage(apparel_brand_logo(scale=2), Normal))
  assert_eq(ops[ops.length() - 2], PulseDrawer(Pin2, 100, 200))
  assert_eq(ops.last(), Some(Beep(2, 2)))
}

///|
test "run_cli_args peripheral flags do not disturb order fields" {
  let cfg = parse_cli_args(
    [
      "--store", "测试门店", "--logo", "--payment", "现金", "--open-drawer",
    ][:],
  )
  assert_eq(cfg.order.store_name, "测试门店")
  assert_eq(cfg.order.payment_method, "现金")
  assert_eq(cfg.with_logo, true)
  assert_eq(cfg.open_drawer, true)
}

///|
test "run_cli_args cash auto drawer visible in text preview" {
  let out = run_cli_args(["--payment", "现金", "--format", "text"][:])
  assert_true(out.contains("[CASH DRAWER: Pin2 100ms/200ms]"))
  assert_true(!out.contains("[BEEP:"))
}

///|
test "run_cli_args svg format with logo uses merged raster spans and badges" {
  let out = run_cli_args(
    ["--logo", "--open-drawer", "--beep", "--format", "svg"][:],
  )
  assert_true(out.has_prefix("<svg"))
  assert_true(out.contains("class=\"raster-dot\""))
  assert_eq(count_occurrences(out, "class=\"caption-badge\""), 2)
  assert_true(out.contains("[CASH DRAWER: Pin2 100ms/200ms]"))
  assert_true(out.contains("[BEEP: 2x (unit 2)]"))
}

///|
test "run_cli_args all format with peripherals stays consistent" {
  let out = run_cli_args(["--logo", "--open-drawer", "--beep"][:])
  assert_true(out.contains("[1] Terminal Virtual Receipt Preview"))
  assert_true(out.contains("[2] Printable ESC/POS Byte Stream"))
  assert_true(out.contains("RASTER Normal"))
  assert_true(out.contains("PULSE_DRAWER Pin2 on=100ms off=200ms"))
  assert_true(out.contains("BEEP count=2 duration=2"))
}

///|
test "run_cli_args --help mentions cash auto drawer behavior" {
  let out = run_cli_args(["--help"][:])
  assert_true(out.contains("--open-drawer"))
  assert_true(out.contains("现金"))
}

///|
test "run_cli_args unknown flag still errors with usage including new flags" {
  let out = run_cli_args(["--laser"][:])
  assert_true(out.contains("error:"))
  assert_true(out.contains("--laser"))
  assert_true(out.contains("--logo"))
  assert_true(out.contains("--beep"))
}

///|
test "run_cli_args --logo --beep without drawer on wechat payment" {
  let hex = run_cli_args(["--logo", "--beep", "--format", "hex"][:])
  assert_true(hex.contains("1D 76 30"))
  assert_true(hex.contains("1B 42 02 02"))
  assert_true(!hex.contains("1B 70"))
}

///|
test "run_cli_args custom paper with all peripherals frames exactly" {
  let out = run_cli_args(
    ["--paper", "42", "--logo", "--open-drawer", "--beep", "--format", "text"][:],
  )
  assert_framed_width(out, 42)
  assert_true(out.contains("[CASH DRAWER:"))
  assert_true(out.contains("[BEEP:"))
}

///|
test "run_cli_args json cash order decodes with auto drawer op" {
  let out = run_cli_args(["--payment", "现金", "--format", "json"][:])
  let receipt = receipt_from_json_string(out)
  assert_eq(receipt.operations().last(), Some(PulseDrawer(Pin2, 100, 200)))
}

///|
test "run_cli_args --open-drawer alone does not beep" {
  let hex = run_cli_args(["--open-drawer", "--format", "hex"][:])
  assert_true(hex.contains("1B 70 00 32 64"))
  assert_true(!hex.contains("1B 42"))
  let text = run_cli_args(["--open-drawer", "--format", "text"][:])
  assert_true(!text.contains("[BEEP:"))
}

///|
test "run_cli_args --beep alone does not open drawer" {
  let hex = run_cli_args(["--beep", "--format", "hex"][:])
  assert_true(hex.contains("1B 42 02 02"))
  assert_true(!hex.contains("1B 70"))
}

///|
test "DitherMode Show and MonoBitmap::to_pbm roundtrip" {
  assert_eq("\{DitherMode::Threshold(128)}", "Threshold(128)")
  assert_eq("\{DitherMode::FloydSteinberg}", "FloydSteinberg")
  assert_eq("\{DitherMode::Atkinson}", "Atkinson")
  let logo = apparel_brand_logo(scale=1)
  let pbm = logo.to_pbm()
  assert_true(pbm.has_prefix("P1\n16 12\n"))
  assert_eq(MonoBitmap::from_pbm(pbm), logo)
}

///|
test "MonoBitmap::from_grayscale halftones mid-gray gradients across dither modes" {
  // Uniform mid-gray (128) becomes all white under Threshold(128), but error
  // diffusion preserves tonal density with mixed black and white dots.
  let uniform = Bytes::make(64, b'\x80')
  let thresh = MonoBitmap::from_grayscale(8, 8, uniform, mode=Threshold(128))
  let fs = MonoBitmap::from_grayscale(8, 8, uniform, mode=FloydSteinberg)
  let atk = MonoBitmap::from_grayscale(8, 8, uniform, mode=Atkinson)
  let count_black = (bmp : MonoBitmap) => {
    let mut n = 0
    for y in 0..<bmp.height {
      for x in 0..<bmp.width {
        if bmp.get_pixel(x, y) {
          n += 1
        }
      }
    }
    n
  }
  assert_eq(count_black(thresh), 0)
  assert_eq(
    count_black(MonoBitmap::from_grayscale(8, 8, uniform, mode=Threshold(256))),
    64,
  )
  assert_true(count_black(fs) >= 24 && count_black(fs) <= 40)
  assert_true(count_black(atk) >= 16 && count_black(atk) <= 40)
  // Verify dithered bitmap encodes and disassembles cleanly via GS v 0.
  let bytes = ReceiptBuilder::new(Mm58)
    .raster_image(atk)
    .build()
    .encode_escpos_checked()
  assert_eq(inspect_escpos(bytes)[1], EvRasterImage(Normal, 1, 8, atk.data))
}

///|
test "MonoBitmap::from_pgm scales P2 samples and rejects malformed headers or samples" {
  let pgm =
    #|P2
    #|# 4x2 gradient with maxval 15
    #|4 2
    #|15
    #|0 5 10 15
    #|15 10 5 0
  let bmp = MonoBitmap::from_pgm(pgm, mode=Threshold(128))
  assert_eq(bmp.width, 4)
  assert_eq(bmp.height, 2)
  assert_true(bmp.get_pixel(0, 0))
  assert_true(bmp.get_pixel(1, 0))
  assert_false(bmp.get_pixel(2, 0))
  assert_false(bmp.get_pixel(3, 0))
  assert_true(bmp.get_pixel(3, 1))
  for
    bad in [
      "P1 2 2 15 0 0 0 0", "P2 0 2 255", "P2 2 2 0 0 0 0 0", "P2 2 2 70000 0 0 0 0",
      "P2 2 2 10 0 5 11 0", "P2 2 2 10 0 5 10",
    ] {
    assert_true((Some(MonoBitmap::from_pgm(bad)) catch { _ => None }) is None)
  }
  assert_true(
    (Some(MonoBitmap::from_grayscale(0, 4, b"")) catch { _ => None }) is None,
  )
  assert_true(
    (Some(MonoBitmap::from_grayscale(3, 2, b"\x00\xFF")) catch { _ => None })
    is None,
  )
}

///|
test "packed raster masks every partial row without changing its JSON or aligned pixels" {
  for
    (width, source, expected) in [
      (1, b"\x7F\xFF", b"\x00\x80"),
      (7, b"\xAB\x01", b"\xAA\x00"),
      (8, b"\x7F\xFF", b"\x7F\xFF"),
      (9, b"\xA5\x7F\x3C\xFF", b"\xA5\x00\x3C\x80"),
    ] {
    let bmp = MonoBitmap::from_packed_bytes(width, 2, source)
    let receipt : Receipt = {
      paper: Mm58,
      ops: [RasterImage(bmp, DoubleWidth)],
    }
    let persisted = receipt.to_json_string()
    let loaded = receipt_from_json_string(persisted)
    let bytes = loaded.encode_escpos_checked()
    assert_eq(inspect_escpos(bytes), [
      EvRasterImage(DoubleWidth, (width + 7) / 8, 2, expected),
    ])
    assert_eq(loaded.to_json_string(), persisted)
    assert_eq(bmp.data, source)
  }
}
