///|
/// Exact cent proration of an order-wide discount onto one sale line.
#derive(Eq, Debug, ToJson)
pub(all) struct LineAllocation {
  sku : String
  name : String
  spec : String
  qty : Int32
  unit_price_cents : Int32
  gross_cents : @bigint.BigInt
  discount_cents : @bigint.BigInt
  net_cents : @bigint.BigInt
  /// Floor refundable cents per single unit (`net_cents / qty`).
  unit_net_cents : @bigint.BigInt
  /// Number of units (`0 ..< qty`) carrying one extra cent so all units sum to `net_cents`.
  remainder_units : Int32
}

///|
/// Prorate an order-wide discount across sale lines using Hamilton's largest
/// remainder method in exact integer cents. Line net amounts always sum to
/// `subtotal - discount_cents` without losing or inventing a cent.
pub fn allocate_sale_discount(
  order : @escpos.ApparelOrder,
) -> Array[LineAllocation] raise StoreError {
  guard !order.items.is_empty() else {
    raise InvalidRecord("销售明细不能为空")
  }
  let n = order.items.length()
  let gross_list : Array[@bigint.BigInt] = []
  let mut gross = 0N
  for item in order.items {
    guard !item.sku.trim().is_empty() &&
      !item.name.trim().is_empty() &&
      !item.spec.trim().is_empty() else {
      raise InvalidRecord("商品编号、名称和规格不能为空")
    }
    guard item.qty > 0 && item.unit_price_cents >= 0 else {
      raise InvalidRecord("数量或单价无效")
    }
    let line_gross = @bigint.BigInt::from_int(item.qty) *
      @bigint.BigInt::from_int(item.unit_price_cents)
    gross_list.push(line_gross)
    gross += line_gross
  }
  let discount = @bigint.BigInt::from_int(order.discount_cents)
  guard discount >= 0N && discount <= gross else {
    raise InvalidRecord("优惠金额无效")
  }
  let discounts = Array::make(n, 0N)
  if gross > 0N && discount > 0N {
    let remainders : Array[(Int32, @bigint.BigInt)] = []
    let mut distributed = 0N
    for i, line_gross in gross_list {
      let num = line_gross * discount
      let base = num / gross
      let rem = num % gross
      discounts[i] = base
      distributed += base
      remainders.push((i, rem))
    }
    let leftover = (discount - distributed).to_int()
    let ranked = FixedArray::from_iter(remainders.iter())
    ranked.stable_sort_by((a, b) => {
      let cmp = b.1.compare(a.1)
      if cmp != 0 {
        cmp
      } else {
        a.0.compare(b.0)
      }
    })
    for k in 0..<leftover {
      let idx = ranked[k].0
      discounts[idx] = discounts[idx] + 1N
    }
  }
  let out : Array[LineAllocation] = []
  for i, item in order.items {
    let g = gross_list[i]
    let d = discounts[i]
    let net = g - d
    let q = @bigint.BigInt::from_int(item.qty)
    let unit_net = net / q
    let rem_units = (net % q).to_int()
    out.push({
      sku: item.sku,
      name: item.name,
      spec: item.spec,
      qty: item.qty,
      unit_price_cents: item.unit_price_cents,
      gross_cents: g,
      discount_cents: d,
      net_cents: net,
      unit_net_cents: unit_net,
      remainder_units: rem_units,
    })
  }
  out
}

///|
/// Compute the exact refundable cents for `returning` items against `order`
/// after accounting for `already_returned` items. Run-length unit buckets
/// refund floor-cent units before remainder-cent units so partial returns
/// cannot over-refund, while returning the entire order across any sequence
/// of partial returns always sums to the exact net paid amount.
pub fn plan_refundable_cents(
  order : @escpos.ApparelOrder,
  already_returned : Array[@escpos.ApparelItem],
  returning : Array[@escpos.ApparelItem],
  fold~ : (String) -> String = String::to_lower,
) -> @bigint.BigInt raise StoreError {
  let mut total = 0N
  for item in plan_refund_items(order, already_returned, returning, fold~) {
    total += @bigint.BigInt::from_int(item.qty) *
      @bigint.BigInt::from_int(item.unit_price_cents)
  }
  total
}

///|
/// Price the requested quantities using the original sale's SKU and description.
/// Split lines at cent boundaries without expanding individual units.
pub fn plan_refund_items(
  order : @escpos.ApparelOrder,
  already_returned : Array[@escpos.ApparelItem],
  returning : Array[@escpos.ApparelItem],
  fold~ : (String) -> String = String::to_lower,
) -> Array[@escpos.ApparelItem] raise StoreError {
  guard !returning.is_empty() else {
    raise InvalidRecord("退回商品不能为空")
  }
  let allocations = allocate_sale_discount(order)
  // Map folded SKU -> refundable price buckets, each tied to a sale line.
  let pools : Map[String, Array[(@bigint.BigInt, @bigint.BigInt, Int32)]] = Map([],
  )
  let sold_totals : Map[String, @bigint.BigInt] = Map([])
  for index, line in allocations {
    let key = fold(line.sku.trim().to_owned())
    let buckets = pools.get_or_default(key, [])
    let base_units = line.qty - line.remainder_units
    if base_units > 0 {
      buckets.push(
        (@bigint.BigInt::from_int(base_units), line.unit_net_cents, index),
      )
    }
    if line.remainder_units > 0 {
      buckets.push(
        (
          @bigint.BigInt::from_int(line.remainder_units),
          line.unit_net_cents + 1N,
          index,
        ),
      )
    }
    pools[key] = buckets
    sold_totals[key] = sold_totals.get_or_default(key, 0N) +
      @bigint.BigInt::from_int(line.qty)
  }
  let prior : Map[String, @bigint.BigInt] = Map([])
  accumulate(prior, already_returned, 1N, fold)
  let current : Map[String, @bigint.BigInt] = Map([])
  accumulate(current, returning, 1N, fold)
  for key, prev_qty in prior {
    let sold = sold_totals.get_or_default(key, 0N)
    guard prev_qty <= sold else {
      raise InvalidRecord("历史退货数量超出原单可退数量")
    }
  }
  let refund : Array[@escpos.ApparelItem] = []
  for key, ret_qty in current {
    guard pools.get(key) is Some(raw_buckets) else {
      raise InvalidRecord("原单不包含该退货商品，无可退数量")
    }
    let prev_qty = prior.get_or_default(key, 0N)
    let sold = sold_totals.get_or_default(key, 0N)
    guard prev_qty + ret_qty <= sold else {
      raise InvalidRecord("退货数量超出原单剩余可退数量")
    }
    let sorted = FixedArray::from_iter(raw_buckets.iter())
    sorted.stable_sort_by((a, b) => a.1.compare(b.1))
    let mut skip = prev_qty
    let mut need = ret_qty
    for pair in sorted {
      let (avail, unit_cents, index) = pair
      let skipped = if skip >= avail { avail } else { skip }
      skip -= skipped
      let rem_avail = avail - skipped
      if rem_avail > 0N && need > 0N {
        let take = if need >= rem_avail { rem_avail } else { need }
        refund.push({
          ..order.items[index],
          qty: take.to_int(),
          unit_price_cents: unit_cents.to_int(),
        })
        need -= take
      }
    }
  }
  refund
}
