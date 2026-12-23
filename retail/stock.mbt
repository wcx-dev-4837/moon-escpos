///|
/// Sales remove stock. A refund can also supply replacement items.
#derive(Eq, Debug)
pub(all) enum Trade {
  Sale(@escpos.ApparelOrder)
  Refund(@escpos.ReturnExchangeOrder)
}

///|
/// Recorded inventory level before and after a confirmed trade for one tracked SKU.
#derive(Eq, Debug, FromJson, ToJson)
pub(all) struct StockChange {
  sku : String
  before : Int32
  after : Int32
}

///|
/// Computed inventory deltas for tracked SKUs alongside unlisted or untracked identifiers.
#derive(Eq, Debug, ToJson)
pub(all) struct StockPlan {
  changes : Array[StockChange]
  skipped : Array[String]
}

///|
/// Capture the historical member id, including for a deleted profile.
/// An empty id identifies a walk-in purchase.
#derive(Eq, Debug)
pub(all) struct Posting {
  trade : Trade
  member_id : String
  changes : Array[StockChange]
}

///|
fn accumulate(
  totals : Map[String, @bigint.BigInt],
  items : Array[@escpos.ApparelItem],
  sign : @bigint.BigInt,
  fold : (String) -> String,
) -> Unit raise StoreError {
  for item in items {
    let key = fold(item.sku.trim().to_owned())
    guard key != "" && item.qty > 0 else {
      raise InvalidRecord("商品编号或数量无效")
    }
    totals[key] = totals.get_or_default(key, 0N) +
      sign * @bigint.BigInt::from_int(item.qty)
  }
}

///|
fn Trade::deltas(
  self : Trade,
  fold : (String) -> String,
) -> Map[String, @bigint.BigInt] raise StoreError {
  let result = Map([])
  match self {
    Sale(order) => accumulate(result, order.items, -1N, fold)
    Refund(order) => {
      accumulate(result, order.returned_items, 1N, fold)
      accumulate(result, order.exchange_items, -1N, fold)
    }
  }
  result
}

///|
/// Compute all changes without mutating the catalog. Combine repeated SKUs
/// before checking bounds so an exchange is treated as one atomic operation.
pub fn plan_stock(
  products : Array[Product],
  trade : Trade,
  fold~ : (String) -> String = String::to_lower,
) -> StockPlan raise StoreError {
  validate_catalog(products, fold~)
  let index : Map[String, Product] = Map([])
  for product in products {
    index[fold(product.sku)] = product
  }
  let changes : Array[StockChange] = []
  let skipped = []
  for key, delta in trade.deltas(fold) {
    guard index.get(key) is Some(p) else {
      skipped.push(key)
      continue
    }
    guard !is_manual_sku(key) else {
      raise InvalidRecord(
        "\{p.sku} 与手工商品编号冲突，请先在商品库中改号",
      )
    }
    guard p.stock is Some(before) else {
      skipped.push(p.sku)
      continue
    }
    let after = @bigint.BigInt::from_int(before) + delta
    guard after >= 0N else {
      raise InvalidRecord("\{p.sku} 库存不足，现有 \{before} 件")
    }
    guard after <= 2147483647N else {
      raise InvalidRecord("\{p.sku} 库存超出上限")
    }
    if delta != 0N {
      changes.push({ sku: p.sku, before, after: after.to_int(), })
    }
  }
  { changes, skipped, }
}

///|
/// Check historical deltas against the receipt, not today's catalog. Match
/// refunds by store and original number regardless of file order or clock skew.
/// Cap cumulative returned cents per SKU at the prorated net for that quantity.
/// External sales without a local match require manual quantity and price checks.
pub fn validate_ledger(
  rows : Array[Posting],
  fold~ : (String) -> String = String::to_lower,
) -> Unit raise StoreError {
  let sales : Map[
    (String, String),
    (String, @escpos.ApparelOrder, Array[@escpos.ApparelItem]),
  ] = Map([])
  let seen : Map[(String, String, Bool), Unit] = Map([])
  for row in rows {
    let (store, number) = match row.trade {
      Sale(s) => (s.store_name, s.order_no)
      Refund(r) => (r.store_name, r.order_no)
    }
    let key = (
      store.trim().to_owned(),
      number.trim().to_owned(),
      row.trade is Sale(_),
    )
    guard !seen.contains(key) else {
      raise InvalidRecord("成交流水单号重复")
    }
    seen[key] = ()
    let delta = row.trade.deltas(fold)
    for c in row.changes {
      let sku = fold(c.sku.trim().to_owned())
      guard c.before >= 0 &&
        c.after >= 0 &&
        c.after != c.before &&
        delta.get(sku) == Some(@bigint.BigInt::from_int(c.after - c.before)) else {
        raise InvalidRecord("库存变化与成交明细不符")
      }
      delta.remove(sku)
    }
    if row.trade is Sale(order) {
      sales[(key.0, key.1)] = (row.member_id, order, [])
    }
  }
  for row in rows {
    guard row.trade is Refund(order) else { continue }
    let key = (
      order.store_name.trim().to_owned(),
      order.original_order_no.trim().to_owned(),
    )
    guard sales.get(key) is Some((owner, _, returned)) else { continue }
    guard owner == row.member_id else {
      raise InvalidRecord("退货会员与原单不一致")
    }
    returned.append(order.returned_items)
  }
  // Compare cumulative gross returns per SKU, independent of the import order.
  // Replacement purchases must never mask an over-refund.
  for _, (_, sale, returned) in sales {
    if returned.is_empty() {
      continue
    }
    let limits : Map[String, @bigint.BigInt] = Map([])
    for item in plan_refund_items(sale, [], returned, fold~) {
      let key = fold(item.sku.trim().to_owned())
      limits[key] = limits.get_or_default(key, 0N) +
        @bigint.BigInt::from_int(item.qty) *
        @bigint.BigInt::from_int(item.unit_price_cents)
    }
    for item in returned {
      let key = fold(item.sku.trim().to_owned())
      guard item.unit_price_cents >= 0 else {
        raise InvalidRecord("退货单价不能为负")
      }
      limits[key] = limits[key] -
        @bigint.BigInt::from_int(item.qty) *
        @bigint.BigInt::from_int(item.unit_price_cents)
      guard limits[key] >= 0N else {
        raise InvalidRecord(
          "商品 \{item.sku} 超出原单可退金额，请按原单实付计算",
        )
      }
    }
  }
}
