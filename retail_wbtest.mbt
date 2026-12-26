///|
fn adjustment(old : Int32, replacement : Int32) -> ReturnExchangeOrder {
  let r = demo_return()
  {
    ..r,
    returned_items: [{ ..r.returned_items[0], unit_price_cents: old, }],
    exchange_items: [{ ..r.exchange_items[0], unit_price_cents: replacement, }],
  }
}

///|
fn reject_return(r : ReturnExchangeOrder) -> Unit raise {
  let rejected = try build_return_exchange_receipt(r) catch {
    InvalidRetailData(_) => true
  } noraise {
    _ => false
  }
  assert_true(rejected)
}

///|
fn reject_shift(r : ShiftSettlementReport) -> Unit raise {
  let rejected = try build_shift_settlement_receipt(r) catch {
    InvalidRetailData(_) => true
  } noraise {
    _ => false
  }
  assert_true(rejected)
}

///|
test "return only reverses all units and shows the original channel" {
  let r = demo_return()
  let order = {
    ..r,
    returned_items: [{ ..r.returned_items[0], qty: 3, }],
    exchange_items: [],
  }
  let t = order.totals()
  assert_eq(t.returned_cents, 18915N)
  assert_eq(t.difference_cents, -18915N)
  let ops = build_return_exchange_receipt(order).operations()
  assert_true(ops.contains(KvLine("应退金额", "RMB 189.15")))
  assert_true(ops.contains(KvLine("原路退款", order.payment_method)))
  assert_false(ops.contains(TextLine("换新商品")))
}

///|
test "return difference rounds neither one-cent refund nor signed rows" {
  let r = adjustment(30, 29)
  assert_eq(r.totals().difference_cents, -1N)
  let ops = build_return_exchange_receipt(r).operations()
  assert_true(ops.contains(Row3("TS-M-WHT @0.30", "-x1", "-0.30")))
  assert_true(ops.contains(Row3("TS-L-BLK @0.29", "+x1", "+0.29")))
  assert_true(ops.contains(KvLine("应退金额", "RMB 0.01")))
}

///|
test "more expensive exchange charges the difference once" {
  let r = adjustment(19999, 20000)
  let ops = build_return_exchange_receipt(r).operations()
  assert_eq(r.totals().difference_cents, 1N)
  assert_true(ops.contains(KvLine("需补差价", "RMB 0.01")))
  assert_true(ops.contains(KvLine("补款方式", "微信支付")))
  assert_false(ops.contains(KvLine("原路退款", "微信支付")))
}

///|
test "equal exchange has no cash movement or automatic pulse" {
  let order = { ..adjustment(7000, 7000), payment_method: "现金", }
  let ops = build_return_exchange_receipt(order).operations()
  assert_true(ops.contains(KvLine("无需补退", "RMB 0.00")))
  assert_eq(ops.last(), Some(Cut(Partial)))
}

///|
test "zero price cannot emit negative zero" {
  let text = build_return_exchange_receipt(adjustment(0, 0)).render_text()
  assert_false(text.contains("-0.00"))
}

///|
test "cash return with explicit drawer opens once after cutting" {
  let r = { ..demo_return(), payment_method: "现金", }
  let receipt = build_return_exchange_receipt(
    r,
    open_drawer=true,
    beep_on_print=true,
  )
  let events = inspect_escpos(receipt.encode_escpos_checked())
  assert_eq(events.filter(e => e is EvPulseDrawer(_, _, _)).length(), 1)
  assert_eq(events[events.length() - 3:].to_owned(), [
    EvCut(Partial),
    EvPulseDrawer(Pin2, 100, 200),
    EvBeep(2, 2),
  ])
}

///|
test "return requires a linked original sale and at least one returned item" {
  reject_return({ ..demo_return(), original_order_no: "  ", })
  reject_return({ ..demo_return(), returned_items: [], })
}

///|
test "negative item prices and nonpositive quantities cannot reverse signs" {
  let r = demo_return()
  reject_return(adjustment(-1, 2))
  reject_return(adjustment(2, -1))
  for qty in [-1, 0] {
    reject_return({ ..r, returned_items: [{ ..r.returned_items[0], qty, }], })
  }
}

///|
test "large return preserves cents across many units and multiple lines" {
  let item = parse_item_spec("大衣,L,2147483647,21474836.47", 1)
  let r = {
    ..demo_return(),
    returned_items: [item, item, item],
    exchange_items: [],
  }
  assert_eq(r.totals().difference_cents, -13835058042397261827N)
}

///|
test "shift amounts include discounts refunds and replacements exactly once" {
  let t = demo_shift().totals()
  assert_eq(t.sale_count, 4)
  assert_eq(t.return_count, 1)
  assert_eq(t.gross_sales_cents, 139200N)
  assert_eq(t.discount_cents, 6000N)
  assert_eq(t.returned_cents, 6305N)
  assert_eq(t.exchange_cents, 5990N)
  assert_eq(t.net_cents, 132885N)
}

///|
test "shift four payment methods reconcile to net" {
  let t = demo_shift().totals()
  assert_eq(t.channel_cents["微信支付"], 63285N)
  assert_eq(t.channel_cents["支付宝"], 25900N)
  assert_eq(t.channel_cents["现金"], 13800N)
  assert_eq(t.channel_cents["银行卡"], 29900N)
  let mut sum = 0N
  for value in t.channel_cents.values() {
    sum += value
  }
  assert_eq(sum, t.net_cents)
}

///|
test "pasted padding cannot split a channel in the printed shift" {
  let original = demo_shift()
  let back = {
    ..original.returns[0],
    payment_method: "\u3000微信支付\uFEFF",
  }
  let shift = { ..original, returns: [back], }
  let totals = shift.totals()
  assert_eq(totals.channel_cents["微信支付"], 63285N)
  assert_eq(totals.channel_cents.length(), 4)
  assert_eq(shift.returns[0].payment_method, "\u3000微信支付\uFEFF")
  reject_shift({ ..shift, returns: [{ ..back, payment_method: "\uFEFF", }], })
}

///|
test "return-only shift can have negative net and no positive sellers" {
  let r = demo_shift()
  let entry = { ..r.returns[0], exchange_items: [], }
  let shift = { ..r, sales: [], returns: [entry], }
  let t = shift.totals()
  assert_eq(t.net_cents, -6305N)
  assert_eq(t.channel_cents["微信支付"], -6305N)
  assert_true(t.best_sellers.is_empty())
  assert_true(
    build_shift_settlement_receipt(shift)
    .render_text()
    .contains("暂无净销量"),
  )
}

///|
test "additional payment channel gets exchange surcharge" {
  let r = demo_shift()
  let entry = r.returns[0]
  let order = {
    ..entry,
    payment_method: "储值卡",
    returned_items: entry.exchange_items,
    exchange_items: entry.returned_items,
  }
  let shift = { ..r, returns: [order], sales: [], }
  let t = shift.totals()
  assert_eq(t.channel_cents["储值卡"], 315N)
  assert_eq(t.net_cents, 315N)
  assert_true(
    build_shift_settlement_receipt(shift)
    .operations()
    .contains(KvLine("储值卡", "3.15")),
  )
}

///|
test "net SKU ranking aggregates sales reversals and exchanges with lexical ties" {
  assert_eq(demo_shift().totals().best_sellers, [
    ("TS-M-WHT", 3N),
    ("HD-XL-BLK", 2N),
    ("JN-L-BLU", 2N),
    ("TS-L-BLK", 1N),
  ])
}

///|
test "quantities and gross can exceed Int32 and Int64" {
  let item = parse_item_spec("百褶裙,S,2147483647,21474836.47", 1)
  let r = demo_shift()
  let shift = {
    ..r,
    sales: [{ ..r.sales[1], items: [item, item, item], }],
    returns: [],
  }
  let t = shift.totals()
  assert_eq(t.net_cents, 13835058042397261827N)
  assert_eq(t.best_sellers, [("ITEM-1", 6442450941N)])
}

///|
test "invalid timestamp with a non-BMP character is rejected without slicing it" {
  reject_shift({ ..demo_shift(), shift_start: Some("202🌙12-10 09:00"), })
}

///|
test "shift derives earliest and latest times across midnight in unsorted data" {
  let r = demo_shift()
  let shift = {
    ..r,
    shift_start: None,
    shift_end: None,
    sales: [{ ..r.sales[0], time: "2026-12-11 01:00", }, r.sales[0]],
    returns: [{ ..r.returns[0], time: "2026-12-10 02:23:45", }],
  }
  let t = shift.totals()
  assert_eq(t.shift_start, "2026-12-10 02:23:45")
  assert_eq(t.shift_end, "2026-12-11 01:00:00")
}

///|
test "empty shift needs explicit bounds and retains four zero channels" {
  let r = { ..demo_shift(), sales: [], returns: [], }
  reject_shift({ ..r, shift_start: None, })
  reject_shift({ ..r, shift_end: None, })
  let t = r.totals()
  assert_eq(t.net_cents, 0N)
  assert_eq(t.channel_cents.length(), 4)
  assert_eq(t.shift_start, "2026-12-10 09:00:00")
  assert_eq(t.shift_end, "2026-12-10 17:00:00")
}

///|
test "out of shift and reversed intervals are rejected" {
  reject_shift({ ..demo_shift(), shift_start: Some("2026-12-10 10:00"), })
  reject_shift({ ..demo_shift(), shift_end: Some("2026-12-10 12:45"), })
  reject_shift({
    ..demo_shift(),
    sales: [],
    returns: [],
    shift_start: Some("2026-12-11 08:00"),
  })
}

///|
test "validate month lengths leap years and local times" {
  assert_eq(shift_time("2024-02-29 23:59"), "2024-02-29 23:59:00")
  for
    bad in [
      "2026-02-29 11:00", "2024-04-31 12:00", "2026-12-10 25:00", "2026-12-10 10:60",
      "2026-12-10 10:00:60", "yesterday",
    ] {
    reject_shift({
      ..demo_shift(),
      sales: [],
      returns: [],
      shift_start: Some(bad),
    })
  }
}

///|
test "sale may be fully discounted but not over-discounted" {
  let r = demo_shift()
  let shift = {
    ..r,
    sales: [{ ..r.sales[0], discount_cents: 69600, }],
    returns: [],
  }
  assert_eq(shift.totals().net_cents, 0N)
  for discount in [-1, 69601] {
    reject_shift({ ..r, sales: [{ ..r.sales[0], discount_cents: discount, }], })
  }
}

///|
test "Z-report with cash never opens the drawer automatically" {
  let ops = build_shift_settlement_receipt(demo_shift()).operations()
  assert_eq(ops.last(), Some(Cut(Partial)))
  assert_false(ops.contains(PulseDrawer(Pin2, 100, 200)))
}

///|
test "default sale and explicit sale remain identical" {
  assert_eq(run_cli_args([][:]), run_cli_args(["--template", "sale"][:]))
  assert_true(cli_usage().contains("--template sale|return|zreport"))
}

///|
test "return JSON and header overrides are independent of argument order" {
  let r = { ..demo_return(), order_no: "R-9", exchange_items: [], }
  let raw = @json.to_json(r).stringify()
  let args = [
    "--order-json", raw, "--cashier", "小张", "--template", "return", "--format",
    "json",
  ]
  let receipt = receipt_from_json_string(run_cli_args(args[:]))
  assert_eq(receipt, build_return_exchange_receipt({ ..r, cashier: "小张", }))
}

///|
test "shift JSON with missing bounds is inferred and supports store override" {
  let shift = { ..demo_shift(), shift_start: None, shift_end: None, }
  let raw = @json.to_json(shift).stringify()
  let out = run_cli_args(
    [
      "--store", "店甲", "--template", "zreport", "--order-json", raw, "--format",
      "json",
    ][:],
  )
  assert_eq(
    receipt_from_json_string(out),
    build_shift_settlement_receipt({ ..shift, store_name: "店甲", }),
  )
}

///|
test "CLI rejects unknown templates and conflicting flags" {
  for
    args in [
      ["--template", "other"],
      ["--template", "return", "--item", "T,S,1,1"],
      ["--template", "zreport", "--payment", "现金"],
      ["--discount", "1", "--template", "zreport"],
      ["--template", "return", "--order-json", "{}"],
      ["--template", "zreport", "--order-json", "{"],
    ] {
    assert_true(run_cli_args_result(args[:]) is Err(_))
  }
}

///|
test "CLI rejects fractional cents and missing original order" {
  let raw = @json.to_json(demo_return()).stringify()
  for
    bad in [
      raw.replace(old="6305", new="6305.1"),
      raw.replace(old=demo_return().original_order_no, new=""),
    ] {
    assert_true(
      run_cli_args_result(["--template", "return", "--order-json", bad][:])
      is Err(_),
    )
  }
}

///|
test "templates roundtrip JSON text SVG and printer commands on all paper widths" {
  for name in ["return", "zreport"] {
    for paper in ["16", "58mm", "80mm"] {
      let args = [
        "--template", name, "--paper", paper, "--logo", "--beep", "--open-drawer",
        "--format", "json",
      ]
      let receipt = receipt_from_json_string(run_cli_args(args[:]))
      assert_all_lines_width(receipt.render_text(), receipt.columns() + 4)
      let raw = receipt.encode_escpos_checked()
      for e in inspect_escpos(raw) {
        assert_false(e is EvUnknown(_))
        if e is EvTextLine(line) {
          assert_true(display_width(line) <= receipt.columns())
        }
      }
      for
        (mode, expected) in [
          ("text", receipt.render_text()),
          ("svg", receipt.render_svg()),
          ("hex", bytes_to_hex(raw)),
          ("disasm", disassemble_escpos(raw)),
        ] {
        args[8] = mode
        assert_eq(run_cli_args(args[:]), expected)
      }
      args[8] = "all"
      assert_true(run_cli_args(args[:]).contains(bytes_to_hex(raw)))
    }
  }
}

///|
test "58mm exchange receipt snapshot" {
  inspect(
    build_return_exchange_receipt(demo_return(), paper=Mm58).render_text(),
    content=(
      #|+----------------------------------+
      #||         MOON APPAREL 旗          |
      #||               舰店               |
      #||     退换货红字冲销单 RETURN      |
      #|| -------------------------------- |
      #|| 退换单号         RT-20261210-003 |
      #|| 原销售单号      POS-20261209-018 |
      #|| 收银员           小月 (工号 007) |
      #|| -------------------------------- |
      #|| 退回商品                         |
      #|| 纯棉基础短袖T恤 (白色/M)         |
      #|| TS-M-WHT @63.05     -x1   -63.05 |
      #|| 退回小计                  -63.05 |
      #|| -------------------------------- |
      #|| 换新商品                         |
      #|| 纯棉基础短袖T恤 (黑色/L)         |
      #|| TS-L-BLK @59.90     +x1   +59.90 |
      #|| 换新小计                   59.90 |
      #|| ================================ |
      #|| 应退金额                RMB 3.15 |
      #|| 原路退款                微信支付 |
      #|| -------------------------------- |
      #||                                  |
      #|| 店长签字 ______________          |
      #||                                  |
      #|| 顾客签字 ______________          |
      #||                                  |
      #||                                  |
      #||                                  |
      #|+- - - - - - - - - - - - - - - - - +
      #|
    ),
  )
}

///|
test "80mm shift receipt snapshot" {
  inspect(
    build_shift_settlement_receipt(demo_shift()).render_text(),
    content=(
      #|+--------------------------------------------------+
      #||               MOON APPAREL 旗舰店                |
      #||              交接班日结单 Z-REPORT               |
      #|| ------------------------------------------------ |
      #|| 收银员                           小月 (工号 007) |
      #|| 班次开始                     2026-12-10 09:00:00 |
      #|| 班次结束                     2026-12-10 17:00:00 |
      #|| ------------------------------------------------ |
      #|| 销售笔数                                       4 |
      #|| 退换笔数                                       1 |
      #|| 销售毛额                                 1392.00 |
      #|| 折扣总额                                  -60.00 |
      #|| 退回金额                                  -63.05 |
      #|| 换新金额                                   59.90 |
      #|| 净实收总额                           RMB 1328.85 |
      #|| ================================================ |
      #|| 分渠道对账                                       |
      #|| 微信支付                                  632.85 |
      #|| 支付宝                                    259.00 |
      #|| 现金                                      138.00 |
      #|| 银行卡                                    299.00 |
      #|| ------------------------------------------------ |
      #|| 热销 SKU 排行 (净件数)                           |
      #|| 1. TS-M-WHT                                   x3 |
      #|| 2. HD-XL-BLK                                  x2 |
      #|| 3. JN-L-BLU                                   x2 |
      #|| 4. TS-L-BLK                                   x1 |
      #|| ------------------------------------------------ |
      #||                                                  |
      #|| 交班人 ______________                            |
      #||                                                  |
      #|| 接班人 ______________                            |
      #||                                                  |
      #||                                                  |
      #||                                                  |
      #|+- - - - - - - - - - - - - - - - - - - - - - - - - +
      #|
    ),
  )
}

///|
test "shift JSON treats null and empty boundaries as omitted" {
  let raw =
    #|{"store_name":"Store","cashier":"Cashier","shift_start":null,"shift_end":"","sales":[],"returns":[]}
  let config = parse_cli_args(["--template", "zreport", "--order-json", raw][:])
  guard config.template is ZReport(report) else { fail("expected shift") }
  assert_eq(report.shift_start, None)
  assert_eq(report.shift_end, None)
}

///|
test "net ranking normalizes SKU case and whitespace and keeps the first spelling" {
  let base = demo_shift()
  let sold = parse_item_spec("Ts-M,白衫,M,1,20", 1)
  let back = { ..sold, sku: "  ts-m  ", }
  let shift = {
    ..base,
    sales: [{ ..base.sales[1], items: [sold], }],
    returns: [
      { ..base.returns[0], returned_items: [back], exchange_items: [], },
    ],
  }
  assert_true(shift.totals().best_sellers.is_empty())
  let exchanged = {
    ..shift,
    returns: [
      { ..shift.returns[0], exchange_items: [{ ..sold, sku: "TS-M", }], },
    ],
  }
  assert_eq(exchanged.totals().best_sellers, [("Ts-M", 1N)])
}
