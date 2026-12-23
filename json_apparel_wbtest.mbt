///|
fn roundtrip_op(op : ReceiptOp) -> Unit raise {
  let receipt : Receipt = { paper: Mm80, ops: [Init, op], }
  let decoded = receipt_from_json(receipt_to_json(receipt))
  assert_eq(decoded, receipt)
  let via_string = receipt_from_json_string(receipt_to_json_string(receipt))
  assert_eq(via_string, receipt)
}

///|
test "json roundtrip Init" {
  roundtrip_op(Init)
}

///|
test "json roundtrip SetAlign all variants" {
  roundtrip_op(SetAlign(Left))
  roundtrip_op(SetAlign(Center))
  roundtrip_op(SetAlign(Right))
}

///|
test "json roundtrip SetBold" {
  roundtrip_op(SetBold(true))
  roundtrip_op(SetBold(false))
}

///|
test "json roundtrip SetUnderline all modes" {
  roundtrip_op(SetUnderline(NoUnderline))
  roundtrip_op(SetUnderline(Single))
  roundtrip_op(SetUnderline(Double))
}

///|
test "json roundtrip SetInvert" {
  roundtrip_op(SetInvert(true))
  roundtrip_op(SetInvert(false))
}

///|
test "json roundtrip SetScale" {
  roundtrip_op(SetScale(1, 2))
  roundtrip_op(SetScale(2, 2))
}

///|
test "json roundtrip ResetStyle" {
  roundtrip_op(ResetStyle)
}

///|
test "json roundtrip TextLine with CJK and escapes" {
  roundtrip_op(TextLine("重磅加绒连帽卫衣 \"黑色\" \\ XL"))
  roundtrip_op(TextLine(""))
}

///|
test "json roundtrip Divider" {
  roundtrip_op(Divider('-'))
  roundtrip_op(Divider('='))
  roundtrip_op(Divider('─'))
}

///|
test "json roundtrip KvLine" {
  roundtrip_op(KvLine("实付金额 (微信支付)", "RMB 498.00"))
}

///|
test "json roundtrip Row3 and Row4" {
  roundtrip_op(Row3("直筒牛仔长裤 (复古蓝/L)", "x1", "259.00"))
  roundtrip_op(Row4("重磅连帽卫衣 (黑色/XL)", "299.00", "x2", "598.00"))
}

///|
test "json roundtrip Barcode all systems" {
  roundtrip_op(Barcode(Ean13, "6901234567892", 64))
  roundtrip_op(Barcode(Code128, "POS-20261209-018", 120))
  roundtrip_op(Barcode(Code39, "MOON", 255))
}

///|
test "json roundtrip QrCode all EC levels" {
  roundtrip_op(QrCode("https://example.com/r/1", 1, L))
  roundtrip_op(QrCode("https://example.com/r/2", 6, M))
  roundtrip_op(QrCode("https://example.com/r/3", 8, Q))
  roundtrip_op(QrCode("https://example.com/r/4", 4, H))
}

///|
test "json roundtrip Feed" {
  roundtrip_op(Feed(0))
  roundtrip_op(Feed(3))
}

///|
test "json roundtrip Cut both modes" {
  roundtrip_op(Cut(Full))
  roundtrip_op(Cut(Partial))
}

///|
test "json roundtrip all PaperWidth presets" {
  for paper in [PaperWidth::Mm58, Mm80, Custom(42), Custom(16)] {
    let receipt = Receipt::new(paper)
    assert_eq(receipt_from_json(receipt.to_json()), receipt)
    assert_eq(receipt_from_json_string(receipt.to_json_string()), receipt)
  }
}

///|
test "receipt JSON preserves the effective width of clamped custom paper" {
  for (input, expected) in [(15, 16), (513, 512)] {
    let receipt = ReceiptBuilder::new(Custom(input)).divider('-').build()
    let restored = receipt_from_json_string(receipt.to_json_string())
    assert_eq(restored.paper_width(), Custom(expected))
    assert_eq(restored.render_text(), receipt.render_text())
  }
}

///|
test "json string is pretty printed with indent 2" {
  let s = Receipt::new(Mm58).to_json_string()
  assert_true(s.contains("\n"))
  assert_true(s.contains("  \"version\": 1"))
}

///|
test "invalid json syntax raises InvalidReceiptJson" {
  let result = try receipt_from_json_string("{not json") catch {
    InvalidReceiptJson(msg) => {
      assert_true(msg.length() > 0)
      true
    }
  } noraise {
    _ => false
  }
  assert_true(result)
}

///|
test "valid json with wrong shape raises InvalidReceiptJson" {
  for raw in ["[]", "42", "{\"paper\":{\"kind\":\"mm80\"}}"] {
    let raised = try receipt_from_json_string(raw) catch {
      InvalidReceiptJson(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "unknown op tag and bad field types raise InvalidReceiptJson" {
  let unknown_op =
    #|{"version":1,"paper":{"kind":"mm80"},"ops":[{"op":"teleport"}]}
  let raised1 = try receipt_from_json_string(unknown_op) catch {
    InvalidReceiptJson(_) => true
  } noraise {
    _ => false
  }
  assert_true(raised1)
  let bad_field =
    #|{"version":1,"paper":{"kind":"mm80"},"ops":[{"op":"feed","lines":"three"}]}
  let raised2 = try receipt_from_json_string(bad_field) catch {
    InvalidReceiptJson(_) => true
  } noraise {
    _ => false
  }
  assert_true(raised2)
}

///|
test "apparel totals keep exact cents beyond Int32 and Int64" {
  let item = parse_item_spec("Tee,L,10000,3000", 1)
  let order = { ..default_demo_order(), items: [item], discount_cents: 125, }
  let ops = build_apparel_receipt(order).operations()
  assert_true(ops.contains(Row3("  ITEM-1 @3000.00", "x10000", "30000000.00")))
  assert_true(
    ops.contains(KvLine("实付金额 (微信支付)", "RMB 29999998.75")),
  )
  let max_item = parse_item_spec("Tee,L,2147483647,21474836.47", 1)
  let big = { ..order, items: [max_item, max_item, max_item], }
  assert_true(
    build_apparel_receipt(big)
    .operations()
    .contains(KvLine("小计", "138350580423972618.27")),
  )
}

///|
test "receipt integer fields reject fractional and out of range values" {
  for
    input in [
      "{\"paper\":{\"kind\":\"custom\",\"columns\":17.5},\"ops\":[]}", "{\"paper\":{\"kind\":\"mm58\"},\"ops\":[{\"op\":\"feed\",\"lines\":2147483648}]}",
      "{\"paper\":{\"kind\":\"mm58\"},\"ops\":[{\"op\":\"pulse_drawer\",\"pin\":2.5,\"on_ms\":10,\"off_ms\":20}]}",
    ] {
    let raised = try receipt_from_json_string(input) catch {
      InvalidReceiptJson(_) => true
    } noraise {
      _ => false
    }
    assert_true(raised)
  }
}

///|
test "format_cents positive negative and padding" {
  inspect(format_cents(29900), content="299.00")
  inspect(format_cents(-6000), content="-60.00")
  inspect(format_cents(0), content="0.00")
  inspect(format_cents(5), content="0.05")
  inspect(format_cents(-5), content="-0.05")
  inspect(format_cents(100), content="1.00")
  inspect(format_cents(123456789), content="1234567.89")
}

///|
fn sample_order() -> ApparelOrder {
  {
    store_name: "MOON APPAREL 旗舰店",
    order_no: "POS-20261209-018",
    cashier: "小月",
    items: [
      {
        sku: "HD-XL-BLK",
        name: "重磅加绒连帽卫衣",
        spec: "黑色/XL",
        qty: 1,
        unit_price_cents: 29900,
      },
      {
        sku: "TS-M-WHT",
        name: "纯棉基础短袖T恤",
        spec: "白色/M",
        qty: 2,
        unit_price_cents: 6900,
      },
    ],
    discount_label: "会员立减",
    discount_cents: 6000,
    payment_method: "微信支付",
    return_url: "https://example.com/order/POS-20261209-018",
    ean13_code: "6901234567892",
  }
}

///|
test "build_apparel_receipt structure and totals" {
  let receipt = build_apparel_receipt(sample_order())
  assert_eq(receipt.paper_width(), Mm80)
  assert_eq(receipt.columns(), 48)
  let ops = receipt.operations()
  assert_eq(ops[0], Init)
  assert_true(ops.contains(TextLine("MOON APPAREL 旗舰店")))
  // subtotal 29900 + 2*6900 = 43700; minus 6000 discount = 37700
  assert_true(ops.contains(KvLine("小计", "437.00")))
  assert_true(ops.contains(KvLine("会员立减", "-60.00")))
  assert_true(ops.contains(KvLine("实付金额 (微信支付)", "RMB 377.00")))
  assert_true(ops.contains(Barcode(Ean13, "6901234567892", 64)))
  assert_true(
    ops.contains(QrCode("https://example.com/order/POS-20261209-018", 6, M)),
  )
  assert_eq(ops.last(), Some(Cut(Partial)))
}

///|
test "build_apparel_receipt custom paper and no discount" {
  let order = { ..sample_order(), discount_cents: 0, ean13_code: "", }
  let receipt = build_apparel_receipt(order, paper=Mm58)
  assert_eq(receipt.columns(), 32)
  let ops = receipt.operations()
  assert_true(ops.contains(KvLine("实付金额 (微信支付)", "RMB 437.00")))
  assert_true(!ops.contains(KvLine("会员立减", "-60.00")))
  for op in ops {
    assert_true(!(op is Barcode(_, _, _)))
  }
}

///|
test "apparel receipt end-to-end json roundtrip and renderers" {
  let receipt = build_apparel_receipt(sample_order(), paper=Custom(40))
  let decoded = receipt_from_json_string(receipt.to_json_string())
  assert_eq(decoded, receipt)
  assert_eq(decoded.render_text(), receipt.render_text())
  assert_eq(decoded.encode_escpos(), receipt.encode_escpos())
  assert_true(receipt.render_svg().length() > 0)
}

///|
test "receipt JSON rejects ambiguous operation tags" {
  let raw =
    #|{"paper":{"kind":"mm58"},"ops":[{"op":"init","op":"feed","lines":3}]}
  assert_true(
    try receipt_from_json_string(raw) catch {
      _ => true
    } noraise {
      _ => false
    },
  )
}

///|
test "receipt version must be exact before conversion to Double" {
  let bad =
    #|{"version":1.0000000000000001,"paper":{"kind":"mm58"},"ops":[]}
  assert_true((Some(receipt_from_json_string(bad)) catch { _ => None }) is None)
}

///|
test "JSON code page must fit a single ESC t byte" {
  for page in [-1, 256] {
    let raw =
      $|{"paper":{"kind":"mm58"},"ops":[{"op":"select_code_page","page":\{page}}]}
    assert_true(
      (Some(receipt_from_json_string(raw)) catch { _ => None }) is None,
    )
  }
}
