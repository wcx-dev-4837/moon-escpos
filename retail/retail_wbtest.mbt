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
  let b : Posting = { trade: exchange("R1"), member_id: "1", changes: [], }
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
