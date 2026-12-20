///|
test "custom items do not inherit the demo discount" {
  let item = "Tee,L,1,9.99"
  let out = run_cli_args(["--item", item, "--format", "text"][:])
  assert_true(out.contains("RMB 9.99"))
  assert_false(out.contains("会员立减"))
  for
    args in [
      ["--discount", "2", "--item", item],
      ["--item", item, "--discount", "2"],
    ] {
    assert_eq(parse_cli_args(args[:]).order.discount_cents, 200)
  }
}

///|
test "explicit flags override the JSON base regardless of argument order" {
  let raw = order_to_json(default_demo_order()).stringify()
  let before = parse_cli_args(
    [
      "--store", "店", "--payment", "现金", "--discount", "1.25", "--order-json",
      raw,
    ][:],
  )
  let after = parse_cli_args(
    [
      "--order-json", raw, "--store", "店", "--payment", "现金", "--discount",
      "1.25",
    ][:],
  )
  assert_eq(before, after)
  assert_eq(before.order.discount_cents, 125)
  assert_eq(before.order.payment_method, "现金")
  assert_eq(
    parse_cli_args(["--order-json", raw][:]).order,
    default_demo_order(),
  )
}

///|
test "prices roundtrip both signed Int32 endpoints" {
  assert_eq(format_cents(parse_price_to_cents("-21474836.48")), "-21474836.48")
  assert_eq(format_cents(parse_price_to_cents("+21474836.47")), "21474836.47")
}

///|
test "CLI rejects overflowing prices quantities and paper sizes" {
  for
    args in [
      ["--discount", "21474836.48"],
      ["--discount", "-21474836.49"],
      ["--discount", "9999999999999999999999999999.99"],
      ["--item", "Tee,M,4294967297,1.00"],
      ["--paper", "4294967312"],
      ["--store", "--beep"],
    ] {
    assert_true(run_cli_args(args[:]).has_prefix("error:"))
  }
}

///|
test "JSON orders reject fractional or overflowing quantities and cents" {
  let raw = order_to_json(default_demo_order()).stringify()
  for
    (field, value) in [
      ("qty", "1.5"),
      ("qty", "2147483648"),
      ("unit_price_cents", "0.1"),
      ("discount_cents", "-2147483649"),
    ] {
    let input = raw.replace(
      old="\"\{field}\":",
      new="\"\{field}\":\{value},\"unused\":",
    )
    assert_true(run_cli_args(["--order-json", input][:]).has_prefix("error:"))
  }
}

///|
test "parse_price_to_cents integer yuan" {
  assert_eq(parse_price_to_cents("299"), 29900)
  assert_eq(parse_price_to_cents("0"), 0)
  assert_eq(parse_price_to_cents("7"), 700)
}

///|
test "parse_price_to_cents one and two decimals" {
  assert_eq(parse_price_to_cents("299.5"), 29950)
  assert_eq(parse_price_to_cents("299.50"), 29950)
  assert_eq(parse_price_to_cents("0.05"), 5)
  assert_eq(parse_price_to_cents(".5"), 50)
}

///|
test "parse_price_to_cents signed amounts" {
  assert_eq(parse_price_to_cents("-60.00"), -6000)
  assert_eq(parse_price_to_cents("-0.05"), -5)
  assert_eq(parse_price_to_cents("+12.34"), 1234)
}

///|
test "parse_price_to_cents exactness without float error" {
  assert_eq(parse_price_to_cents("0.29"), 29)
  assert_eq(parse_price_to_cents("1.15"), 115)
  assert_eq(parse_price_to_cents("899.99"), 89999)
  assert_eq(format_cents(parse_price_to_cents("899.99")), "899.99")
}

///|
test "parse_price_to_cents rejects malformed prices" {
  for bad in ["", "abc", "1.234", "1.", "1,5", "--1", "1.2.3", "-"] {
    let raised = try parse_price_to_cents(bad) catch {
      InvalidCliArg(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "parse_item_spec four fields auto sku" {
  let item = parse_item_spec("羊毛大衣,驼色/M,1,899.00", 3)
  assert_eq(item, {
    sku: "ITEM-3",
    name: "羊毛大衣",
    spec: "驼色/M",
    qty: 1,
    unit_price_cents: 89900,
  })
}

///|
test "parse_item_spec five fields explicit sku" {
  let item = parse_item_spec("JK-01,牛仔外套,蓝色/L,2,259.5", 1)
  assert_eq(item, {
    sku: "JK-01",
    name: "牛仔外套",
    spec: "蓝色/L",
    qty: 2,
    unit_price_cents: 25950,
  })
}

///|
test "parse_item_spec trims spaces around fields" {
  let item = parse_item_spec("TS-9, 纯棉T恤 , 白色/M ,2, 69", 1)
  assert_eq(item.sku, "TS-9")
  assert_eq(item.name, "纯棉T恤")
  assert_eq(item.spec, "白色/M")
  assert_eq(item.qty, 2)
  assert_eq(item.unit_price_cents, 6900)
}

///|
test "parse_item_spec rejects bad field counts and values" {
  for
    bad in [
      "只有三个字段,a,1", "a,b,1,2,3,4", "卫衣,黑色/XL,0,299", "卫衣,黑色/XL,x,299",
      "卫衣,黑色/XL,1,免费", ",黑色/XL,1,299",
    ] {
    let raised = try parse_item_spec(bad, 1) catch {
      InvalidCliArg(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "order json roundtrip via tree and string" {
  let order = default_demo_order()
  let decoded = order_from_json_string(order_to_json(order).stringify())
  assert_eq(decoded, order)
}

///|
test "order_from_json_string rejects malformed input" {
  for bad in ["{not json", "[]", "{\"store_name\":\"x\"}"] {
    let raised = try order_from_json_string(bad) catch {
      InvalidCliArg(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "default_demo_order matches known demo totals" {
  let order = default_demo_order()
  assert_eq(order.items.length(), 3)
  let receipt = build_apparel_receipt(order)
  let ops = receipt.operations()
  // 29900 + 25900 + 2*6900 = 69600; minus 6000 = 63600
  assert_true(ops.contains(KvLine("小计", "696.00")))
  assert_true(ops.contains(KvLine("实付金额 (微信支付)", "RMB 636.00")))
}

///|
test "parse_cli_args defaults to demo order on 80mm all" {
  let cfg = parse_cli_args([][:])
  assert_eq(cfg.paper, Mm80)
  assert_eq(cfg.format, All)
  assert_eq(cfg.show_help, false)
  assert_eq(cfg.order, default_demo_order())
}

///|
test "parse_cli_args repeatable --item replaces demo items" {
  let args = [
    "--item", "羊毛大衣,驼色/M,1,899.00", "--item", "JK-01,牛仔外套,蓝色/L,2,259.5",
  ]
  let cfg = parse_cli_args(args[:])
  assert_eq(cfg.order.items.length(), 2)
  assert_eq(cfg.order.items[0].sku, "ITEM-1")
  assert_eq(cfg.order.items[0].unit_price_cents, 89900)
  assert_eq(cfg.order.items[1].sku, "JK-01")
  assert_eq(cfg.order.items[1].qty, 2)
  assert_eq(cfg.order.store_name, default_demo_order().store_name)
}

///|
test "parse_cli_args --paper presets and custom columns" {
  assert_eq(parse_cli_args(["--paper", "58mm"][:]).paper, Mm58)
  assert_eq(parse_cli_args(["--paper", "80mm"][:]).paper, Mm80)
  assert_eq(parse_cli_args(["--paper", "42"][:]).paper, Custom(42))
}

///|
test "parse_cli_args --format all modes" {
  let cases : Array[(String, OutputFormat)] = [
    ("all", All),
    ("text", TextOnly),
    ("hex", HexOnly),
    ("disasm", DisasmOnly),
    ("svg", SvgOnly),
    ("json", JsonOnly),
  ]
  for (flag, expected) in cases {
    assert_eq(parse_cli_args(["--format", flag][:]).format, expected)
  }
}

///|
test "parse_cli_args --help and -h" {
  assert_true(parse_cli_args(["--help"][:]).show_help)
  assert_true(parse_cli_args(["-h"][:]).show_help)
}

///|
test "parse_cli_args header payment discount barcode qr flags" {
  let args = [
    "--store", "测试门店", "--order-no", "POS-1", "--cashier", "阿月", "--discount",
    "12.50", "--discount-label", "促销立减", "--payment", "支付宝", "--barcode",
    "6900000000001", "--qr", "https://example.com/r/1",
  ]
  let cfg = parse_cli_args(args[:])
  assert_eq(cfg.order.store_name, "测试门店")
  assert_eq(cfg.order.order_no, "POS-1")
  assert_eq(cfg.order.cashier, "阿月")
  assert_eq(cfg.order.discount_cents, 1250)
  assert_eq(cfg.order.discount_label, "促销立减")
  assert_eq(cfg.order.payment_method, "支付宝")
  assert_eq(cfg.order.ean13_code, "6900000000001")
  assert_eq(cfg.order.return_url, "https://example.com/r/1")
}

///|
test "parse_cli_args --order-json base order ignores later --item replacement" {
  let raw = order_to_json(default_demo_order()).stringify()
  let args = ["--order-json", raw, "--item", "临时商品,均码,1,10"]
  let cfg = parse_cli_args(args[:])
  assert_eq(cfg.order.items, default_demo_order().items)
}

///|
test "parse_cli_args invalid args raise InvalidCliArg" {
  let bad_cases : Array[Array[String]] = [
    ["--bogus", "x"],
    ["--paper"],
    ["--paper", "wide"],
    ["--format", "yaml"],
    ["--discount", "free"],
    ["--item", "不完整"],
    ["--order-json", "{bad"],
  ]
  for args in bad_cases {
    let raised = try parse_cli_args(args[:]) catch {
      InvalidCliArg(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "run_cli_args --help returns usage text" {
  let out = run_cli_args(["--help"][:])
  assert_eq(out, cli_usage())
  assert_true(out.contains("--item"))
  assert_true(out.contains("--paper"))
}

///|
test "run_cli_args invalid flag reports error plus usage" {
  let out = run_cli_args(["--nope", "1"][:])
  assert_true(out.contains("error:"))
  assert_true(out.contains("--nope"))
  assert_true(out.contains("Usage:"))
}

///|
test "run_cli_args custom Chinese items produce valid ESC/POS hex stream" {
  let args = [
    "--paper", "58mm", "--format", "hex", "--item", "羊毛大衣,驼色/M,1,899.00",
    "--item", "JK-01,牛仔外套,蓝色/L,2,259.5",
  ]
  let hex = run_cli_args(args[:])
  assert_true(hex.has_prefix("1B 40"))
  assert_true(hex.contains("1D 56 01"))
  // UTF-8 of 羊 (U+7F8A) is E7 BE 8A
  assert_true(hex.contains("E7 BE 8A"))
  let buf = Buffer()
  for part in hex.split(" ") {
    let p = part.to_owned()
    let chars = p.to_array()
    assert_eq(chars.length(), 2)
    let hi = chars[0].to_int()
    let lo = chars[1].to_int()
    let digit = (c : Int32) => {
      if c <= '9'.to_int() {
        c - '0'.to_int()
      } else {
        c - 'A'.to_int() + 10
      }
    }
    buf.write_byte((digit(hi) * 16 + digit(lo)).to_byte())
  }
  let events = inspect_escpos(buf.to_bytes())
  assert_eq(events[0], EvInit)
  assert_eq(events.last(), Some(EvCut(Partial)))
  let mut found_coat = false
  let mut found_jacket = false
  for ev in events {
    match ev {
      EvTextLine(line) => {
        if line.contains("羊毛大衣") {
          found_coat = true
        }
        if line.contains("牛仔外套") {
          found_jacket = true
        }
      }
      _ => ()
    }
  }
  assert_true(found_coat)
  assert_true(found_jacket)
}

///|
test "run_cli_args text format renders framed virtual preview" {
  let args = ["--format", "text", "--item", "真丝衬衫,白色/S,1,399"]
  let out = run_cli_args(args[:])
  assert_true(out.has_prefix("+"))
  assert_true(out.contains("真丝衬衫"))
  assert_true(out.contains("399.00"))
  assert_true(!out.contains("[2] Printable"))
}

///|
test "run_cli_args disasm format lists semantic commands" {
  let out = run_cli_args(
    ["--format", "disasm", "--item", "羊毛大衣,驼色/M,1,899"][:],
  )
  assert_true(out.has_prefix("INIT"))
  assert_true(out.contains("CUT Partial"))
  assert_true(out.contains("TEXT \"羊毛大衣"))
}

///|
test "run_cli_args svg format renders standalone svg" {
  let out = run_cli_args(
    ["--format", "svg", "--item", "羊毛大衣,驼色/M,1,899"][:],
  )
  assert_true(out.has_prefix("<svg"))
  assert_true(out.contains("</svg>"))
  assert_true(out.contains("羊毛大衣"))
}

///|
test "run_cli_args json format roundtrips through receipt codec" {
  let out = run_cli_args(
    ["--format", "json", "--item", "羊毛大衣,驼色/M,1,899"][:],
  )
  let receipt = receipt_from_json_string(out)
  assert_eq(receipt.paper_width(), Mm80)
  assert_true(
    receipt.operations().contains(TextLine("羊毛大衣 (驼色/M)")),
  )
}

///|
test "run_cli_args all format prints three labeled sections" {
  let out = run_cli_args(["--item", "羊毛大衣,驼色/M,1,899.00"][:])
  assert_true(out.contains("[1] Terminal Virtual Receipt Preview"))
  assert_true(out.contains("[2] Printable ESC/POS Byte Stream"))
  assert_true(out.contains("[3] SVG & JSON Virtual Output Summary"))
  assert_true(out.contains("byte count:"))
  assert_true(out.contains("1B 40"))
  assert_true(out.contains("Disassembled command summary:"))
  assert_true(out.contains("--item"))
}

///|
test "run_cli_args_result validates protocol and sale retail invariants on all formats" {
  for mode in ["all", "text", "hex", "disasm", "svg", "json"] {
    assert_true(
      run_cli_args_result(["--barcode", "abc", "--format", mode][:]) is Err(_),
    )
  }
  let empty_items = order_to_json({ ..default_demo_order(), items: [], }).stringify()
  let neg_item_json = order_to_json({
    ..default_demo_order(),
    items: [{ ..default_demo_order().items[0], unit_price_cents: -100, }],
  }).stringify()
  for
    args in [
      ["--item", "卫衣,黑色/XL,1,-299.00"],
      ["--discount", "-50.00"],
      ["--item", "T恤,M,1,10.00", "--discount", "10.01"],
      ["--discount", "10.00", "--discount-label", "   "],
      ["--store", "  "],
      ["--order-no", ""],
      ["--cashier", " "],
      ["--payment", ""],
      ["--order-json", empty_items],
      ["--order-json", neg_item_json],
    ] {
    assert_true(run_cli_args_result(args[:]) is Err(_))
  }
}

///|
test "sales reject duplicate fields in the order and its items" {
  let raw = order_to_json(default_demo_order()).stringify()
  for field in ["discount_cents", "qty"] {
    let duplicate = raw.replace(
      old="\"\{field}\":",
      new="\"\{field}\":1,\"\{field}\":",
    )
    assert_true(run_cli_args_result(["--order-json", duplicate][:]) is Err(_))
  }
}

///|
test "custom sales never inherit unrelated demo credentials" {
  for
    args in [
      ["--order-no", "ORD-999"],
      ["--item", "A,L,1,10"],
      ["--store", "分店"],
    ] {
    let order = parse_cli_args(args[:]).order
    assert_eq(order.return_url, "")
    assert_eq(order.ean13_code, "")
  }
  let only_qr = parse_cli_args(["--qr", "https://example.org/r"][:]).order
  assert_eq(only_qr.return_url, "https://example.org/r")
  assert_eq(only_qr.ean13_code, "")
  let only_code = parse_cli_args(["--barcode", "123456789012"][:]).order
  assert_eq(only_code.return_url, "")
  assert_eq(only_code.ean13_code, "123456789012")
}

///|
test "demo and JSON receipts retain their own credentials" {
  let demo = default_demo_order()
  let sample = parse_cli_args(["--format", "svg", "--paper", "58mm"][:]).order
  assert_eq(sample.ean13_code, demo.ean13_code)
  assert_eq(sample.return_url, demo.return_url)
  let source = {
    ..demo,
    return_url: "https://example.org/actual",
    ean13_code: "123456789012",
  }
  let raw = order_to_json(source).stringify()
  let actual = parse_cli_args(["--order-json", raw, "--store", "分店"][:]).order
  assert_eq(actual.return_url, source.return_url)
  assert_eq(actual.ean13_code, source.ean13_code)
}
