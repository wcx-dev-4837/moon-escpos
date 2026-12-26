///|
fn shirt() -> Product {
  {
    sku: "TS-M",
    name: "短袖",
    color: "蓝",
    size: "M",
    barcode: "0123456",
    unit_price_cents: 1200,
    stock: Some(5),
  }
}

///|
fn purchase(qty : Int32) -> Trade {
  let demo = @escpos.default_demo_order()
  Sale({
    ..demo,
    store_name: "一店",
    order_no: "S1",
    payment_method: "现金",
    discount_cents: 200,
    items: [
      {
        sku: " ts-M ",
        name: "短袖",
        spec: "蓝/M",
        qty,
        unit_price_cents: 1200,
      },
    ],
  })
}

///|
fn exchange(number : String) -> Trade {
  Refund({
    store_name: "一店",
    order_no: number,
    original_order_no: "S1",
    cashier: "月",
    payment_method: "微信",
    returned_items: [
      {
        sku: "TS-M",
        name: "短袖",
        spec: "蓝/M",
        qty: 1,
        unit_price_cents: 1100,
      },
    ],
    exchange_items: [
      {
        sku: "XL",
        name: "短袖",
        spec: "蓝/XL",
        qty: 1,
        unit_price_cents: 1500,
      },
    ],
  })
}

///|
test "stock is staged, untracked variants skipped and exchanges restock" {
  let p = shirt()
  let plan = plan_stock([p], purchase(2))
  assert_eq(plan.changes, [{ sku: "TS-M", before: 5, after: 3, }])
  assert_eq(p.stock, Some(5))
  let back = plan_stock(
    [p, { ..p, sku: "XL", barcode: "", stock: None, }],
    exchange("R"),
  )
  assert_eq(back.changes, [{ sku: "TS-M", before: 5, after: 6, }])
  assert_eq(back.skipped, ["XL"])
}

///|
test "stock may never underflow or overflow" {
  assert_true(
    (Some(plan_stock([shirt()], purchase(6))) catch { _ => None }) is None,
  )
  assert_true(
    (Some(plan_stock([{ ..shirt(), stock: Some(2147483647), }], exchange("R"))) catch {
      _ => None
    })
    is None,
  )
}

///|
test "invalid or duplicate product and member identifiers are rejected" {
  let p = shirt()
  assert_true(
    (Some(validate_catalog([p, { ..p, sku: "ts-m", barcode: "", }])) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(validate_catalog([p, { ..p, sku: "XL", }])) catch { _ => None })
    is None,
  )
  assert_true(
    (Some(validate_catalog([{ ..p, stock: Some(-1), }])) catch { _ => None })
    is None,
  )
  let a : Member = { id: "1", code: "VIP", name: "佟", phone: "+123456", }
  validate_members([a, { ..a, id: "2", code: "02", phone: "", }])
  assert_true(
    (Some(validate_members([a, { ..a, id: "2", code: "vip", phone: "", }])) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(validate_members([a, { ..a, id: "2", code: "02", }])) catch {
      _ => None
    })
    is None,
  )
}

///|
test "ledger matches original order independent of position and tracks total refunds" {
  let a : Posting = {
    trade: purchase(1),
    member_id: "1",
    changes: [{ sku: "TS-M", before: 3, after: 2, }],
  }
  guard exchange("R1") is Refund(r) else { fail("missing return") }
  let b : Posting = {
    trade: Refund({
      ..r,
      returned_items: [{ ..r.returned_items[0], unit_price_cents: 1000, }],
    }),
    member_id: "1",
    changes: [],
  }
  validate_ledger([b])
  validate_ledger([b, a])
  assert_true(
    (Some(validate_ledger([a, b, { ..b, trade: exchange("R2"), }])) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(validate_ledger([a, { ..b, member_id: "", }])) catch { _ => None })
    is None,
  )
  assert_true((Some(validate_ledger([a, a])) catch { _ => None }) is None)
  assert_true(
    (Some(
      validate_ledger([
        { ..a, changes: [{ sku: "TS-M", before: 3, after: 1, }], },
      ]),
    ) catch {
      _ => None
    })
    is None,
  )
}

///|
test "sales totals use net units, exchange differences and local payment days" {
  let summary = sales_report([
    ("2026-12-01", purchase(2)),
    ("2026-12-02", exchange("R")),
  ])
  assert_eq(summary.net, 2600N)
  assert_eq(summary.days, [("2026-12-01", 2200N), ("2026-12-02", 400N)])
  assert_eq(summary.channels, [("现金", 2200N), ("微信", 400N)])
  assert_eq(summary.products.length(), 2)
  assert_eq(summary.products[0].units, 1N)
  assert_eq(summary.products[0].amount, 1300N)
  assert_eq(summary.products[1].amount, 1500N)
}

///|
test "reports combine padded payment methods without changing embedded spaces" {
  guard purchase(2) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let ret : Trade = Refund({ ..r, payment_method: "\u00A0现金\u3000", })
  let separate : Trade = Sale({ ..s, payment_method: "现 金", })
  let rows = [("D", purchase(2)), ("D", ret), ("D", separate)]
  let report = sales_report(rows)
  assert_eq(report.channels, [("现金", 2600N), ("现 金", 2200N)])
  assert_eq(report.products[0].sku, " ts-M ")
  let bad : Trade = Sale({ ..s, payment_method: "\uFEFF", })
  assert_true((Some(sales_report([("D", bad)])) catch { _ => None }) is None)
}

///|
test "public reports reject blank product identifiers, names and descriptions" {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let line = s.items[0]
  for
    item in [
      { ..line, sku: "\u3000", },
      { ..line, name: "\u00A0", },
      { ..line, spec: "\uFEFF", },
    ] {
    let cases : Array[Trade] = [
      Refund({ ..r, returned_items: [item], }),
      Refund({ ..r, exchange_items: [item], }),
      Sale({ ..s, items: [item], }),
    ]
    for bad in cases {
      assert_true(
        (Some(sales_report([("D", bad)])) catch { _ => None }) is None,
      )
    }
  }
}

///|
test "allocate_sale_discount conserves exact cents and splits unit remainders" {
  let demo = @escpos.default_demo_order()
  // 3 identical 10.00 items + 1 7.00 item = 37.00 gross, 5.00 (500c) discount -> 3200c net.
  let order : @escpos.ApparelOrder = {
    ..demo,
    discount_cents: 500,
    items: [
      { sku: "A", name: "T恤", spec: "白/M", qty: 3, unit_price_cents: 1000, },
      {
        sku: "B",
        name: "袜子",
        spec: "均码",
        qty: 1,
        unit_price_cents: 700,
      },
    ],
  }
  let lines = allocate_sale_discount(order)
  assert_eq(lines.length(), 2)
  // 3000 * 500 / 3700 = 405 rem 1500; 700 * 500 / 3700 = 94 rem 2200 -> B gets +1c (95c).
  assert_eq(lines[0].discount_cents, 405N)
  assert_eq(lines[0].net_cents, 2595N)
  assert_eq(lines[0].unit_net_cents, 865N)
  assert_eq(lines[0].remainder_units, 0)
  assert_eq(lines[1].discount_cents, 95N)
  assert_eq(lines[1].net_cents, 605N)
  assert_eq(lines[0].net_cents + lines[1].net_cents, 3200N)
}

///|
test "plan_refundable_cents prevents penny arbitrage across partial returns and sums to exact net" {
  let demo = @escpos.default_demo_order()
  // 3 units at 1000c = 3000c gross, 100c discount -> 2900c net (966c + 967c + 967c).
  let item : @escpos.ApparelItem = {
    sku: "TS-M",
    name: "短袖",
    spec: "白/M",
    qty: 3,
    unit_price_cents: 1000,
  }
  let order : @escpos.ApparelOrder = {
    ..demo,
    discount_cents: 100,
    items: [item],
  }
  let one = { ..item, qty: 1, }
  let r1 = plan_refundable_cents(order, [], [one])
  let r2 = plan_refundable_cents(order, [one], [one])
  let r3 = plan_refundable_cents(order, [{ ..item, qty: 2, }], [one])
  assert_eq(r1, 966N)
  assert_eq(r2, 967N)
  assert_eq(r3, 967N)
  assert_eq(r1 + r2 + r3, 2900N)
  // Over-returning or returning an unknown SKU is rejected.
  assert_true(
    (Some(plan_refundable_cents(order, [{ ..item, qty: 3, }], [one])) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(plan_refundable_cents(order, [], [{ ..one, sku: "UNKNOWN", }])) catch {
      _ => None
    })
    is None,
  )
}

///|
test "search_products splits mixed Unicode whitespace and BOM between terms" {
  let product = shirt()
  let other = { ..product, sku: "TS-L", color: "白", }
  assert_eq(
    search_products([product, other], "短袖\u00A0\u2009蓝\uFEFFts-m"),
    [product],
  )
}

///|
test "CSV header protects formulas after mixed controls and Unicode spaces" {
  let csv = format_reconcile_csv(
    [],
    timestamp_header="\u0001\uFEFF\u202F\u2009+1",
  )
  assert_true(csv.has_prefix("\uFEFF\"'\u0001\uFEFF\u202F\u2009+1\",门店,"))
}

///|
test "search_products, scan_product and format_reconcile_csv run in portable MoonBit" {
  let a = shirt()
  let b : Product = {
    sku: "0123456",
    name: "牛仔外套",
    color: "深蓝",
    size: "XL",
    barcode: "6900001",
    unit_price_cents: 25900,
    stock: None,
  }
  assert_eq(search_products([a, b], "牛仔 xl"), [b])
  assert_eq(search_products([a, b], "  "), [a, b])
  assert_eq(scan_product([a, b], "6900001"), Matched(b))
  assert_eq(scan_product([a, b], "ts-m"), Matched(a))
  // "0123456" matches `a.barcode` AND `b.sku` -> Ambiguous!
  assert_eq(scan_product([a, b], "0123456"), Ambiguous)
  assert_eq(scan_product([a, b], "NONE"), NotFound)
  assert_eq(scan_product([a, b], "   "), NotFound)
  let csv = format_reconcile_csv([
    {
      time: "2026-12-09 10:00:00",
      store: "A,\"B\"",
      cashier: "@月",
      is_sale: true,
      order_no: "=1+2",
      original_order_no: "",
      payment_method: "  +现金",
      gross: 4611686014132420609N,
      discount: 0N,
      returned: 0N,
      exchanged: 0N,
      net: -910N,
    },
  ])
  assert_true(csv.has_prefix("\uFEFF保存时间（本地）,"))
  assert_true(csv.contains("\"A,\"\"B\"\"\""))
  assert_true(csv.contains("\"'@月\""))
  assert_true(csv.contains("\"'=1+2\""))
  assert_true(csv.contains("\"'  +现金\""))
  assert_true(csv.contains(",46116860141324206.09,0.00,0.00,0.00,-9.10\r\n"))
  let guarded_header = format_reconcile_csv([], timestamp_header="=CMD,1")
  assert_true(guarded_header.has_prefix("\uFEFF\"'=CMD,1\",门店,"))
}

///|
test "linked ledger caps refund by SKU even if replacement costs more" {
  let sale : Posting = { trade: purchase(1), member_id: "", changes: [], }
  let refund : Posting = { trade: exchange("R"), member_id: "", changes: [], }
  assert_true(
    (Some(validate_ledger([refund, sale])) catch { _ => None }) is None,
  )
}

///|
test "audit locates rejected records without exposing member IDs or losing quantities" {
  fn rejection(rows : Array[Posting]) -> String {
    ignore(audit_refunds(rows)) catch {
      InvalidRecord(message) => return message
    }
    ""
  }
  let a : Posting = { trade: purchase(1), member_id: "", changes: [], }
  let b : Posting = { ..a, trade: exchange("R1"), }
  let c = { ..b, trade: exchange("R2"), }
  let duplicate = rejection([a, b, a])
  for token in ["一店", "S1", "重复", "第 1", "第 3"] {
    assert_true(duplicate.contains(token))
  }
  let over = rejection([b, a, c])
  assert_eq(over, rejection([c, b, a]))
  for
    token in [
      "一店", "S1", "ts-m", "可退数量", "累计 2 件", "原售 1 件",
    ] {
    assert_true(over.contains(token))
  }
  let mismatch = rejection([a, { ..b, member_id: "private-id", }])
  assert_true(mismatch.contains("S1") && mismatch.contains("R1"))
  assert_false(mismatch.contains("private-id"))
}

///|
test "audit groups two returns by store and SKU with cent-precise references" {
  guard purchase(2) is Sale(s) && exchange("R1") is Refund(r) else {
    fail("fixtures")
  }
  let item = { ..s.items[0], qty: 1, unit_price_cents: 500, }
  let a : Posting = {
    trade: Sale({ ..s, items: [item, item], }),
    member_id: "",
    changes: [],
  }
  let refund = { ..r, returned_items: [{ ..item, sku: "TS-M", }], }
  let b : Posting = { ..a, trade: Refund(refund), }
  let c = { ..b, trade: Refund({ ..refund, order_no: "R2", }), }
  let other = { ..b, trade: Refund({ ..refund, store_name: "二店", }), }
  let audit = audit_refunds([c, other, a, b])
  assert_eq(audit.unmatched.length(), 1)
  assert_eq(audit.unmatched[0].store, "二店")
  assert_eq(audit.excess.length(), 1)
  let issue = audit.excess[0]
  assert_eq(issue.refund_nos, ["R1", "R2"])
  assert_eq(issue.sku, "ts-m")
  assert_eq(issue.limit_cents, 800N)
  assert_eq(issue.refunded_cents, 1000N)
  assert_eq(issue.excess_cents, 200N)
  assert_true(
    (Some(validate_ledger([c, other, a, b])) catch { _ => None }) is None,
  )
}

///|
test "audit does not offset excess across SKUs or duplicate a refund reference" {
  guard purchase(1) is Sale(s) && exchange("R1") is Refund(r) else {
    fail("fixtures")
  }
  let item = { ..s.items[0], qty: 2, unit_price_cents: 200, }
  let second = { ..item, sku: "XL", unit_price_cents: 400, }
  let a : Posting = {
    trade: Sale({ ..s, items: [item, second], discount_cents: 0, }),
    member_id: "",
    changes: [],
  }
  let line = { ..item, qty: 1, unit_price_cents: 250, }
  let b = {
    ..a,
    trade: Refund({
      ..r,
      returned_items: [line, line, { ..second, unit_price_cents: 350, }],
    }),
  }
  let report = audit_refunds([a, b])
  assert_eq(report.excess.length(), 1)
  assert_eq(report.excess[0].excess_cents, 100N)
  assert_eq(report.excess[0].refund_nos, ["R1"])
  assert_true(audit_refunds([a]).excess.is_empty())
}

///|
test "refund audit order is stable across file order, stores and external references" {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let a : Posting = {
    trade: Sale({ ..s, store_name: "A", }),
    member_id: "",
    changes: [],
  }
  let b = { ..a, trade: Sale({ ..s, store_name: "B", }), }
  let ar = { ..a, trade: Refund({ ..r, store_name: "A", }), }
  let br = { ..a, trade: Refund({ ..r, store_name: "B", }), }
  let x = { ..a, trade: Refund({ ..r, order_no: "X", }), }
  let y = { ..a, trade: Refund({ ..r, order_no: "Y", }), }
  let left = audit_refunds([a, ar, b, br, x, y])
  let right = audit_refunds([y, x, br, b, ar, a])
  assert_eq(left, right)
  assert_eq(right.excess[0].store, "A")
  assert_eq(right.unmatched[0].refund_no, "X")
}

///|
/// Each trade must fail independently, even with no other entries to match it.
fn invalid_movements() -> Array[Trade] raise {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  [
    Sale({ ..s, discount_cents: 1201, }),
    Sale({ ..s, discount_cents: -1, }),
    Sale({
      ..s,
      items: [{ ..s.items[0], unit_price_cents: -1, }],
      discount_cents: 0,
    }),
    Sale({ ..s, items: [], discount_cents: 0, }),
    Refund({
      ..r,
      returned_items: [{ ..r.returned_items[0], unit_price_cents: -1, }],
    }),
    Refund({
      ..r,
      exchange_items: [{ ..r.exchange_items[0], unit_price_cents: -1, }],
    }),
    Refund({ ..r, returned_items: [], }),
  ]
}

///|
test "stock planning rejects invalid amounts and missing sale or return lines" {
  for trade in invalid_movements() {
    assert_true(
      (Some(plan_stock([shirt()], trade)) catch { _ => None }) is None,
    )
  }
}

///|
test "invalid movements cannot be counted as zero-value trades" {
  for trade in invalid_movements() {
    assert_true((Some(trade.amounts()) catch { _ => None }) is None)
    assert_true(
      (Some(sales_report([("day", trade)])) catch { _ => None }) is None,
    )
  }
  assert_eq(sales_report([]).net, 0N)
}

///|
test "ledger rejects invalid standalone trades without requiring a matched sale" {
  for trade in invalid_movements() {
    let row : Posting = { trade, member_id: "", changes: [], }
    assert_true((Some(validate_ledger([row])) catch { _ => None }) is None)
  }
}

///|
test "audit rejects invalid trades before classifying unmatched refunds" {
  for trade in invalid_movements() {
    let row : Posting = { trade, member_id: "", changes: [], }
    assert_true((Some(audit_refunds([row])) catch { _ => None }) is None)
  }
}

///|
test "fully discounted sales and valid zero-price external returns still move stock" {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let free : Trade = Sale({ ..s, discount_cents: 1200, })
  let external : Trade = Refund({
    ..r,
    original_order_no: "external",
    returned_items: [{ ..r.returned_items[0], unit_price_cents: 0, }],
    exchange_items: [],
  })
  let a = plan_stock([shirt()], free)
  let b = plan_stock([{ ..shirt(), stock: Some(4), }], external)
  assert_eq(a.changes[0].after, 4)
  assert_eq(b.changes[0].after, 5)
  let rows : Array[Posting] = [
    { trade: free, member_id: "", changes: a.changes, },
    { trade: external, member_id: "", changes: b.changes, },
  ]
  validate_ledger(rows)
  assert_eq(audit_refunds(rows).unmatched[0].original_no, "external")
}

///|
test "padded refund references retain the original amount and member constraints" {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let a : Posting = { trade: Sale(s), member_id: "M", changes: [], }
  let b : Posting = {
    ..a,
    trade: Refund({
      ..r,
      store_name: "\u3000一店",
      original_order_no: "S1\uFEFF",
    }),
  }
  let audit = audit_refunds([b, a])
  assert_true(audit.unmatched.is_empty())
  assert_eq(audit.excess[0].excess_cents, 100N)
  assert_true((Some(validate_ledger([a, b])) catch { _ => None }) is None)
  assert_true(
    (Some(audit_refunds([a, { ..b, member_id: "other", }])) catch { _ => None })
    is None,
  )
  for number in ["S 1", "S1\u0085"] {
    let other = { ..b, trade: Refund({ ..r, original_order_no: number, }), }
    assert_eq(audit_refunds([a, other]).unmatched.length(), 1)
  }
}

///|
test "padded SKU matches one inventory entry, one paid price and one report line" {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let item = { ..s.items[0], sku: "\u00A0TS-M\u3000", }
  let sale = { ..s, items: [item], }
  let stock = plan_stock([shirt()], Sale(sale))
  assert_eq(stock.changes, [{ sku: "TS-M", before: 5, after: 4, }])
  let ret = plan_refund_items(sale, [], r.returned_items)
  assert_eq(ret[0].unit_price_cents, 1000)
  assert_eq(ret[0].sku, item.sku)
  let back : Trade = Refund({ ..r, exchange_items: [], })
  let stats = sales_report([("day", Sale(sale)), ("day", back)])
  assert_eq(stats.products.length(), 1)
  assert_eq(stats.products[0].units, 0N)
}

///|
test "catalog and member keys cannot contain invisible padding" {
  let p = shirt()
  let m : Member = { id: "m", name: "甲", code: "vip", phone: "", }
  for
    pad in [
      "\u3000", "\uFEFF", "\u00A0", "\u2028", "\u2007", "\u202F", "\u205F",
    ] {
    assert_true(
      (Some(validate_catalog([{ ..p, sku: pad + p.sku, }])) catch { _ => None })
      is None,
    )
    assert_true(
      (Some(validate_members([{ ..m, code: m.code + pad, }])) catch {
        _ => None
      })
      is None,
    )
    assert_true(scan_product([p], pad + p.sku + pad) is Matched(_))
  }
}

///|
test "ledger cannot accept a blank sale number or classify an empty original as external" {
  guard purchase(1) is Sale(s) && exchange("R") is Refund(r) else {
    fail("fixtures")
  }
  let cases : Array[Trade] = [
    Sale({ ..s, order_no: "\u3000", }),
    Refund({ ..r, store_name: "\uFEFF", }),
    Refund({ ..r, original_order_no: "\u00A0", }),
  ]
  for trade in cases {
    let row : Posting = { trade, member_id: "", changes: [], }
    assert_true((Some(audit_refunds([row])) catch { _ => None }) is None)
  }
}
