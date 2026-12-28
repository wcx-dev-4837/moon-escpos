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
    let key = fold(@fields.trim(item.sku))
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
  // Reject invalid amounts before planning stock or classifying external returns.
  ignore(self.amounts())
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
  let result = audit_refunds(rows, fold~)
  if result.excess is [issue, ..] {
    raise InvalidRecord(
      "商品 \{issue.sku} 超出原单可退金额，请按原单实付计算",
    )
  }
}

///|
/// A cumulative over-refund on one SKU. References identify all contributing
/// returns, not an inference about which cashier made an error.
#derive(Eq, Debug, ToJson)
pub(all) struct RefundExcess {
  store : String
  original_no : String
  sku : String
  refund_nos : Array[String]
  limit_cents : @bigint.BigInt
  refunded_cents : @bigint.BigInt
  excess_cents : @bigint.BigInt
}

///|
/// No matching sale in this store. Manual verification is required.
#derive(Eq, Debug, ToJson)
pub(all) struct UnmatchedRefund {
  store : String
  original_no : String
  refund_no : String
}

///|
/// Read-only diagnostics, never an authorization to post or restore.
#derive(Eq, Debug, ToJson)
pub(all) struct RefundAudit {
  excess : Array[RefundExcess]
  unmatched : Array[UnmatchedRefund]
}

///|
/// Report all monetary excesses in a structurally valid ledger. Duplicate
/// identities, invalid movements, member or quantity errors still raise.
pub fn audit_refunds(
  rows : Array[Posting],
  fold~ : (String) -> String = String::to_lower,
) -> RefundAudit raise StoreError {
  let result : RefundAudit = { excess: [], unmatched: [], }
  let sales : Map[
    (String, String),
    (String, @escpos.ApparelOrder, Array[@escpos.ReturnExchangeOrder]),
  ] = Map([])
  let seen : Map[(String, String, Bool), Int32] = Map([])
  for index, row in rows {
    let (store, number) = match row.trade {
      Sale(s) => (s.store_name, s.order_no)
      Refund(r) => (r.store_name, r.order_no)
    }
    let key = (@fields.trim(store), @fields.trim(number), row.trade is Sale(_))
    guard key.0 != "" && key.1 != "" else {
      raise InvalidRecord("门店和成交单号不能为空")
    }
    if seen.get(key) is Some(first) {
      raise InvalidRecord(
        "第 \{first} 笔和第 \{index + 1} 笔流水 · \{key.0} · \{key.1} 单号重复",
      )
    }
    seen[key] = index + 1
    let delta = row.trade.deltas(fold)
    for c in row.changes {
      let sku = fold(@fields.trim(c.sku))
      guard c.before >= 0 &&
        c.after >= 0 &&
        c.after != c.before &&
        delta.get(sku) == Some(@bigint.BigInt::from_int(c.after - c.before)) else {
        raise InvalidRecord(
          "第 \{index + 1} 笔流水 · \{key.0} · \{key.1} · 商品 \{sku} 库存变化与成交明细不符",
        )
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
      @fields.trim(order.store_name),
      @fields.trim(order.original_order_no),
    )
    guard key.1 != "" else { raise InvalidRecord("原单号不能为空") }
    guard sales.get(key) is Some((owner, _, returns)) else {
      result.unmatched.push({
        store: key.0,
        original_no: key.1,
        refund_no: @fields.trim(order.order_no),
      })
      continue
    }
    guard owner == row.member_id else {
      let number = @fields.trim(order.order_no)
      raise InvalidRecord(
        "\{key.0} · 退货单 \{number} 与原单 \{key.1} 的会员不一致",
      )
    }
    returns.push(order)
  }
  // Compare cumulative gross returns per SKU, independent of the import order.
  // Replacement purchases must never mask an over-refund.
  for identity, (_, sale, returns) in sales {
    if returns.is_empty() {
      continue
    }
    let returned = []
    let references : Map[String, Array[String]] = Map([])
    let amounts : Map[String, @bigint.BigInt] = Map([])
    for order in returns {
      let number = @fields.trim(order.order_no)
      for item in order.returned_items {
        returned.push(item)
        let key = fold(@fields.trim(item.sku))
        let ids = references.get_or_default(key, [])
        if ids.last() != Some(number) {
          ids.push(number)
        }
        references[key] = ids
        amounts[key] = amounts.get_or_default(key, 0N) +
          @bigint.BigInt::from_int(item.qty) *
          @bigint.BigInt::from_int(item.unit_price_cents)
      }
    }
    let limits : Map[String, @bigint.BigInt] = Map([])
    for item in plan_refund_items(sale, [], returned, fold~) {
      let key = fold(@fields.trim(item.sku))
      limits[key] = limits.get_or_default(key, 0N) +
        @bigint.BigInt::from_int(item.qty) *
        @bigint.BigInt::from_int(item.unit_price_cents)
    }
    for sku, amount in amounts {
      let limit = limits[sku]
      if amount > limit {
        let ids = references[sku]
        ids.sort()
        result.excess.push({
          store: identity.0,
          original_no: identity.1,
          sku,
          refund_nos: ids,
          limit_cents: limit,
          refunded_cents: amount,
          excess_cents: amount - limit,
        })
      }
    }
  }
  result.excess.sort_by((a, b) => {
    (a.store, a.original_no, a.sku).compare((b.store, b.original_no, b.sku))
  })
  result.unmatched.sort_by((a, b) => {
    (a.store, a.original_no, a.refund_no).compare(
      (b.store, b.original_no, b.refund_no),
    )
  })
  result
}
