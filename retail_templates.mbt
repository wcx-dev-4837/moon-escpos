///|
/// Sales use the existing CliConfig.order. Other templates carry their own data.
#derive(Eq, Debug)
pub(all) enum ReceiptTemplate {
  Sale
  ReturnExchange(ReturnExchangeOrder)
  ZReport(ShiftSettlementReport)
}

///|
fn[T : @json.FromJson] decode_template(
  raw : String,
  name : String,
) -> T raise CliParseError {
  guard raw.length() <= MAX_RECEIPT_JSON_UNITS else {
    raise InvalidCliArg(
      "\{name} JSON exceeds size budget (\{MAX_RECEIPT_JSON_UNITS} code units)",
    )
  }
  let json = parse_integer_json(raw) catch {
    InvalidReceiptJson(err) =>
      raise InvalidCliArg("invalid \{name} JSON: \{err}")
  }
  // Web forms can export unset shift boundaries as null or empty strings.
  if name == "zreport" && json is Object(fields) {
    for key in ["shift_start", "shift_end"] {
      match fields.get(key) {
        Some(Null) | Some(String("")) => fields.remove(key)
        _ => ()
      }
    }
  }
  @json.from_json(json) catch {
    err => raise InvalidCliArg("invalid \{name} fields: \{err}")
  }
}

///|
fn demo_return() -> ReturnExchangeOrder {
  let sale = default_demo_order()
  let tee = sale.items[2]
  {
    store_name: sale.store_name,
    order_no: "RT-20261210-003",
    original_order_no: sale.order_no,
    cashier: sale.cashier,
    // 1190 cents of the 6000-cent discount go to the two tees.
    returned_items: [{ ..tee, qty: 1, unit_price_cents: 6305, }],
    exchange_items: [
      {
        ..tee,
        sku: "TS-L-BLK",
        spec: "黑色/L",
        qty: 1,
        unit_price_cents: 5990,
      },
    ],
    payment_method: sale.payment_method,
  }
}

///|
fn demo_shift() -> ShiftSettlementReport {
  let sale = default_demo_order()
  let refund = demo_return()
  {
    store_name: sale.store_name,
    cashier: sale.cashier,
    shift_start: Some("2026-12-10 09:00"),
    shift_end: Some("2026-12-10 17:00"),
    sales: [
      {
        time: "2026-12-10 09:35",
        payment_method: sale.payment_method,
        items: sale.items,
        discount_cents: sale.discount_cents,
      },
      {
        time: "2026-12-10 10:20",
        payment_method: "现金",
        items: [sale.items[2]],
        discount_cents: 0,
      },
      {
        time: "2026-12-10 12:50",
        payment_method: "支付宝",
        items: [sale.items[1]],
        discount_cents: 0,
      },
      {
        time: "2026-12-10 15:10",
        payment_method: "银行卡",
        items: [sale.items[0]],
        discount_cents: 0,
      },
    ],
    returns: [
      {
        time: "2026-12-10 13:40",
        payment_method: refund.payment_method,
        returned_items: refund.returned_items,
        exchange_items: refund.exchange_items,
      },
    ],
  }
}

///|
/// Build the selected template with the same paper and peripheral controls.
pub fn CliConfig::build_receipt(self : CliConfig) -> Receipt raise RetailError {
  let paper = self.paper
  let with_logo = self.with_logo
  let open_drawer = self.open_drawer
  let beep_on_print = self.beep_on_print
  match self.template {
    Sale => {
      let order = self.order
      guard !@fields.blank(order.store_name) &&
        !@fields.blank(order.order_no) &&
        !@fields.blank(order.cashier) &&
        !@fields.blank(order.payment_method) else {
        raise InvalidRetailData(
          "sale requires store_name, order_no, cashier and payment_method",
        )
      }
      ignore(sale_totals(order.items, order.discount_cents))
      guard order.discount_cents == 0 || !@fields.blank(order.discount_label) else {
        raise InvalidRetailData("sale discount requires discount_label")
      }
      build_apparel_receipt(
        order,
        paper~,
        with_logo~,
        open_drawer~,
        beep_on_print~,
      )
    }
    ReturnExchange(order) =>
      build_return_exchange_receipt(
        order,
        paper~,
        with_logo~,
        open_drawer~,
        beep_on_print~,
      )
    ZReport(report) =>
      build_shift_settlement_receipt(
        report,
        paper~,
        with_logo~,
        open_drawer~,
        beep_on_print~,
      )
  }
}
