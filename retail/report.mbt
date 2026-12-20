///|
/// Line amounts and report totals are integer cents, serialized as decimal strings.
#derive(Eq, Debug, ToJson)
pub(all) struct Amounts {
  gross : @bigint.BigInt
  discount : @bigint.BigInt
  returned : @bigint.BigInt
  exchanged : @bigint.BigInt
  net : @bigint.BigInt
}

///|
/// Net sold units and undiscounted line revenue for one grouped SKU.
#derive(Eq, Debug, ToJson)
pub(all) struct ProductTotal {
  sku : String
  name : String
  units : @bigint.BigInt
  amount : @bigint.BigInt
}

///|
/// Products are ranked by net units. Per-product revenue excludes order-wide
/// discounts, which are deducted once at the receipt level.
#derive(Eq, Debug, ToJson)
pub(all) struct SalesReport {
  sales : Int32
  returns : Int32
  gross : @bigint.BigInt
  discount : @bigint.BigInt
  returned : @bigint.BigInt
  exchanged : @bigint.BigInt
  net : @bigint.BigInt
  days : Array[(String, @bigint.BigInt)]
  channels : Array[(String, @bigint.BigInt)]
  products : Array[ProductTotal]
  amounts : Array[Amounts]
}

///|
fn subtotal(
  items : Array[@escpos.ApparelItem],
) -> @bigint.BigInt raise StoreError {
  let mut total = 0N
  for line in items {
    guard line.qty > 0 && line.unit_price_cents >= 0 else {
      raise InvalidRecord("数量或单价无效")
    }
    total += @bigint.BigInt::from_int(line.qty) *
      @bigint.BigInt::from_int(line.unit_price_cents)
  }
  total
}

///|
/// Compute signed cash movement. A return is negative unless replacements
/// cost more than the returned items.
pub fn Trade::amounts(self : Trade) -> Amounts raise StoreError {
  match self {
    Sale(s) => {
      let gross = subtotal(s.items)
      let discount = @bigint.BigInt::from_int(s.discount_cents)
      guard discount >= 0N && discount <= gross else {
        raise InvalidRecord("优惠金额无效")
      }
      { gross, discount, returned: 0N, exchanged: 0N, net: gross - discount, }
    }
    Refund(r) => {
      let returned = subtotal(r.returned_items)
      let exchanged = subtotal(r.exchange_items)
      {
        gross: 0N,
        discount: 0N,
        returned,
        exchanged,
        net: exchanged - returned,
      }
    }
  }
}

///|
/// Pass the local business day with each trade. No dependence on the machine's
/// clock, time zone or browser storage. Equal ranks preserve encounter order.
pub fn sales_report(
  records : Array[(String, Trade)],
  fold~ : (String) -> String = String::to_lower,
) -> SalesReport raise StoreError {
  let days : Map[String, @bigint.BigInt] = Map([])
  let channels : Map[String, @bigint.BigInt] = Map([])
  let grouped : Map[String, ProductTotal] = Map([])
  let amounts = []
  let mut sales = 0
  let mut gross = 0N
  let mut discount = 0N
  let mut returned = 0N
  let mut exchanged = 0N
  let count = (items : Array[@escpos.ApparelItem], sign : @bigint.BigInt) => {
    for line in items {
      let key = fold(line.sku.trim().to_owned())
      let before = grouped.get_or_default(key, {
        sku: line.sku,
        name: line.name,
        units: 0N,
        amount: 0N,
      })
      let units = sign * @bigint.BigInt::from_int(line.qty)
      grouped[key] = {
        ..before,
        units: before.units + units,
        amount: before.amount +
        units * @bigint.BigInt::from_int(line.unit_price_cents),
      }
    }
  }
  for pair in records {
    let (day, trade) = pair
    let row = trade.amounts()
    let channel = match trade {
      Sale(s) => {
        sales += 1
        count(s.items, 1N)
        s.payment_method
      }
      Refund(r) => {
        count(r.returned_items, -1N)
        count(r.exchange_items, 1N)
        r.payment_method
      }
    }
    gross += row.gross
    discount += row.discount
    returned += row.returned
    exchanged += row.exchanged
    days[day] = days.get_or_default(day, 0N) + row.net
    channels[channel] = channels.get_or_default(channel, 0N) + row.net
    amounts.push(row)
  }
  let products = FixedArray::from_iter(grouped.values())
  products.stable_sort_by((a, b) => b.units.compare(a.units))
  {
    sales,
    returns: records.length() - sales,
    gross,
    discount,
    returned,
    exchanged,
    net: gross - discount - returned + exchanged,
    days: days.to_array(),
    channels: channels.to_array(),
    products: products.iter().to_array(),
    amounts,
  }
}
