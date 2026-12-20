///|
/// A dry-run checkout. No device or persistent storage is involved.
fn checkout() -> String raise {
  let product : @retail.Product = {
    sku: "TS-M",
    name: "短袖",
    color: "蓝",
    size: "M",
    barcode: "0012345",
    stock: Some(5),
    unit_price_cents: 1200,
  }
  let order : @escpos.ApparelOrder = {
    store_name: "一店",
    cashier: "小月",
    order_no: "S-001",
    items: [
      {
        sku: product.sku,
        name: product.name,
        spec: "蓝/M",
        qty: 2,
        unit_price_cents: product.unit_price_cents,
      },
    ],
    discount_cents: 200,
    discount_label: "优惠",
    payment_method: "现金",
    ean13_code: "",
    return_url: "",
  }
  let trade : @retail.Trade = Sale(order)
  let plan = @retail.plan_stock([product], trade)
  @retail.validate_ledger([{ trade, member_id: "", changes: plan.changes, }])
  let totals = @retail.sales_report([("2026-12-01", trade)])
  guard plan.changes is [change] && totals.products is [item] else {
    fail("expected one tracked SKU")
  }
  "\{change.sku} \{change.before} -> \{change.after} | net \{totals.net} cents | \{item.units} units"
}

///|
fn main {
  println(checkout() catch { err => abort(err.to_string()) })
}
