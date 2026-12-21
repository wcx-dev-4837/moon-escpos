///|
/// Output rendering modes selectable via `--format`.
#derive(Eq, Debug)
pub(all) enum OutputFormat {
  All
  TextOnly
  HexOnly
  DisasmOnly
  SvgOnly
  JsonOnly
}

///|
/// Errors raised while parsing CLI arguments or order JSON.
#derive(Eq, Debug)
pub(all) suberror CliParseError {
  InvalidCliArg(String)
}

///|
pub impl Show for CliParseError with fn output(self, logger) {
  match self {
    InvalidCliArg(msg) => logger.write_string("InvalidCliArg(\{msg})")
  }
}

///|
fn parse_decimal_digits(s : StringView) -> Int32? {
  guard s.length() > 0 else { return None }
  let mut value = 0
  for c in s {
    guard c >= '0' && c <= '9' else { return None }
    let digit = c.to_int() - '0'.to_int()
    guard value <= (2147483647 - digit) / 10 else { return None }
    value = value * 10 + digit
  }
  Some(value)
}

///|
/// Parse a yuan amount ("299", "299.5", "299.50", "-60.00") into exact
/// integer cents using pure integer arithmetic (no floating point error).
pub fn parse_price_to_cents(s : String) -> Int32 raise CliParseError {
  let negative = s.has_prefix("-")
  let unsigned = if negative || s.has_prefix("+") { s[1:] } else { s[:] }
  let invalid = InvalidCliArg("invalid price: \"\{s}\"")
  guard !unsigned.is_empty() else { raise invalid }
  let (whole, cents) = match unsigned.split_once(".") {
    None => (unsigned, 0)
    Some((whole, fraction)) => {
      guard fraction.length() <= 2 &&
        parse_decimal_digits(fraction) is Some(value) else {
        raise InvalidCliArg(
          "price \"\{s}\" must have one or two decimal digits after '.'",
        )
      }
      (whole, if fraction.length() == 1 { value * 10 } else { value })
    }
  }
  let yuan = if whole.is_empty() {
    0
  } else {
    guard parse_decimal_digits(whole) is Some(value) else { raise invalid }
    value
  }
  let magnitude = yuan.to_int64() * 100L + cents.to_int64()
  let total = if negative { -magnitude } else { magnitude }
  guard total >= -2147483648L && total <= 2147483647L else {
    raise InvalidCliArg("price out of range: \"\{s}\"")
  }
  total.to_int()
}

///|
/// Parse a comma-separated item spec: either 4 fields
/// `name,spec,qty,price_yuan` (auto SKU `ITEM-{index}`) or 5 fields
/// `sku,name,spec,qty,price_yuan`.
pub fn parse_item_spec(
  spec : String,
  index : Int32,
) -> ApparelItem raise CliParseError {
  let fields = spec
    .split(",")
    .map(part => part.trim(chars=" ").to_owned())
    .to_array()
  let (sku, name, item_spec, qty_str, price_str) = match fields {
    [name, item_spec, qty_str, price_str] =>
      ("ITEM-\{index}", name, item_spec, qty_str, price_str)
    [sku, name, item_spec, qty_str, price_str] =>
      (sku, name, item_spec, qty_str, price_str)
    _ =>
      raise InvalidCliArg(
        "--item expects 4 fields name,spec,qty,price or 5 fields sku,name,spec,qty,price; got: \"\{spec}\"",
      )
  }
  guard name.length() > 0 && item_spec.length() > 0 && sku.length() > 0 else {
    raise InvalidCliArg("--item has an empty sku/name/spec field: \"\{spec}\"")
  }
  guard parse_decimal_digits(qty_str) is Some(qty) && qty > 0 else {
    raise InvalidCliArg("--item qty must be a positive integer: \"\{spec}\"")
  }
  let cents = parse_price_to_cents(price_str) catch {
    InvalidCliArg(_) =>
      raise InvalidCliArg("--item price must be a yuan amount: \"\{spec}\"")
  }
  guard cents >= 0 else {
    raise InvalidCliArg("--item price must be nonnegative: \"\{spec}\"")
  }
  { sku, name, spec: item_spec, qty, unit_price_cents: cents, }
}

///|
/// Serialize an apparel order to a lossless JSON tree.
pub fn order_to_json(order : ApparelOrder) -> Json {
  @json.to_json(order)
}

///|
/// Decode a sales order, retaining the CLI's positive quantity requirement.
pub fn order_from_json_string(raw : String) -> ApparelOrder raise CliParseError {
  let order : ApparelOrder = decode_template(raw, "sale")
  for item in order.items {
    guard item.qty > 0 else {
      raise InvalidCliArg("order json item qty must be positive")
    }
  }
  order
}

///|
/// Built-in demo apparel order used when no `--item` / `--order-json` is given.
pub fn default_demo_order() -> ApparelOrder {
  {
    store_name: "MOON APPAREL 旗舰店",
    order_no: "POS-20261209-018",
    cashier: "小月 (工号 007)",
    items: [
      {
        sku: "HD-XL-BLK",
        name: "重磅加绒连帽卫衣",
        spec: "黑色/XL",
        qty: 1,
        unit_price_cents: 29900,
      },
      {
        sku: "JN-L-BLU",
        name: "直筒牛仔长裤",
        spec: "复古蓝/L",
        qty: 1,
        unit_price_cents: 25900,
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
/// Fully resolved CLI configuration for one receipt run.
#derive(Eq, Debug)
pub(all) struct CliConfig {
  template : ReceiptTemplate
  paper : PaperWidth
  format : OutputFormat
  show_help : Bool
  /// Used only by Sale. Call build_receipt() to dispatch all three templates.
  order : ApparelOrder
  with_logo : Bool
  open_drawer : Bool
  beep_on_print : Bool
}

///|
fn parse_paper_arg(s : String) -> PaperWidth raise CliParseError {
  match s {
    "58mm" => Mm58
    "80mm" => Mm80
    _ => {
      guard parse_decimal_digits(s) is Some(cols) &&
        cols >= MIN_PAPER_COLUMNS &&
        cols <= MAX_PAPER_COLUMNS else {
        raise InvalidCliArg(
          "--paper expects 58mm, 80mm or an integer column count in \{MIN_PAPER_COLUMNS}..=\{MAX_PAPER_COLUMNS}; got \"\{s}\"",
        )
      }
      Custom(cols)
    }
  }
}

///|
fn parse_format_arg(s : String) -> OutputFormat raise CliParseError {
  match s {
    "all" => All
    "text" => TextOnly
    "hex" => HexOnly
    "disasm" => DisasmOnly
    "svg" => SvgOnly
    "json" => JsonOnly
    _ =>
      raise InvalidCliArg(
        "--format expects all|text|hex|disasm|svg|json; got \"\{s}\"",
      )
  }
}

///|
/// Parse CLI flags into a `CliConfig`. Repeatable `--item` specs replace the
/// demo items unless `--order-json` supplies the base order.
pub fn parse_cli_args(
  args : ArrayView[String],
) -> CliConfig raise CliParseError {
  let mut paper : PaperWidth = Mm80
  let mut format : OutputFormat = All
  let mut show_help = false
  let mut with_logo = false
  let mut open_drawer = false
  let mut beep_on_print = false
  let mut template_name = "sale"
  let mut raw_order : String? = None
  let mut store_name = None
  let mut order_no = None
  let mut cashier = None
  let mut discount_cents = None
  let mut discount_label = None
  let mut payment_method = None
  let mut ean13_code = None
  let mut return_url = None
  let custom_items : Array[ApparelItem] = []
  let mut i = 0
  let n = args.length()
  let next_value = (flag : String) => {
    guard i < n && !args[i].has_prefix("--") && args[i] != "-h" else {
      raise InvalidCliArg("missing value for flag \{flag}")
    }
    let value = args[i]
    i += 1
    value
  }
  while i < n {
    let arg = args[i]
    i += 1
    match arg {
      "--help" | "-h" => show_help = true
      "--logo" => with_logo = true
      "--open-drawer" => open_drawer = true
      "--beep" => beep_on_print = true
      "--template" => template_name = next_value(arg)
      "--paper" => paper = parse_paper_arg(next_value(arg))
      "--format" => format = parse_format_arg(next_value(arg))
      "--store" => store_name = Some(next_value(arg))
      "--order-no" => order_no = Some(next_value(arg))
      "--cashier" => cashier = Some(next_value(arg))
      "--discount" => {
        let value = next_value(arg)
        let cents = parse_price_to_cents(value) catch {
          InvalidCliArg(_) =>
            raise InvalidCliArg(
              "--discount expects a yuan amount; got \"\{value}\"",
            )
        }
        guard cents >= 0 else {
          raise InvalidCliArg(
            "--discount must be nonnegative; got \"\{value}\"",
          )
        }
        discount_cents = Some(cents)
      }
      "--discount-label" => discount_label = Some(next_value(arg))
      "--payment" => payment_method = Some(next_value(arg))
      "--barcode" => ean13_code = Some(next_value(arg))
      "--qr" => return_url = Some(next_value(arg))
      "--order-json" => raw_order = Some(next_value(arg))
      "--item" =>
        custom_items.push(
          parse_item_spec(next_value(arg), custom_items.length() + 1),
        )
      _ => raise InvalidCliArg("unknown flag: \{arg}")
    }
  }
  // Delay JSON decoding until all flags are known, including a trailing --template.
  guard template_name == "sale" ||
    template_name == "return" ||
    template_name == "zreport" else {
    raise InvalidCliArg("--template expects sale|return|zreport")
  }
  if template_name != "sale" &&
    (
      !custom_items.is_empty() ||
      discount_cents is Some(_) ||
      discount_label is Some(_) ||
      ean13_code is Some(_) ||
      return_url is Some(_)
    ) {
    raise InvalidCliArg(
      "--item, --discount, --discount-label, --barcode and --qr require --template sale",
    )
  }
  let template : ReceiptTemplate = match template_name {
    "return" => {
      let r : ReturnExchangeOrder = match raw_order {
        Some(raw) => decode_template(raw, "return")
        None => demo_return()
      }
      ReturnExchange({
        ..r,
        store_name: store_name.unwrap_or(r.store_name),
        cashier: cashier.unwrap_or(r.cashier),
        order_no: order_no.unwrap_or(r.order_no),
        payment_method: payment_method.unwrap_or(r.payment_method),
      })
    }
    "zreport" => {
      if order_no is Some(_) || payment_method is Some(_) {
        raise InvalidCliArg(
          "--order-no and --payment cannot override a shift ledger",
        )
      }
      let report : ShiftSettlementReport = match raw_order {
        Some(raw) => decode_template(raw, "zreport")
        None => demo_shift()
      }
      ZReport({
        ..report,
        store_name: store_name.unwrap_or(report.store_name),
        cashier: cashier.unwrap_or(report.cashier),
      })
    }
    _ => Sale
  }
  let base = match (template, raw_order) {
    (Sale, Some(raw)) => order_from_json_string(raw)
    _ => default_demo_order()
  }
  let (items, default_discount) = if raw_order is None &&
    !custom_items.is_empty() {
    (custom_items, 0)
  } else {
    (base.items, base.discount_cents)
  }
  // Only an unmodified demo sale should inherit the sample credentials.
  // Output and printer settings do not change the identity of an order.
  let keep_codes = raw_order is Some(_) ||
    (
      custom_items.is_empty() &&
      store_name is None &&
      order_no is None &&
      cashier is None &&
      payment_method is None &&
      discount_cents is None &&
      discount_label is None &&
      ean13_code is None &&
      return_url is None
    )
  let (default_barcode, default_url) = if keep_codes {
    (base.ean13_code, base.return_url)
  } else {
    ("", "")
  }
  let order : ApparelOrder = {
    store_name: store_name.unwrap_or(base.store_name),
    order_no: order_no.unwrap_or(base.order_no),
    cashier: cashier.unwrap_or(base.cashier),
    items,
    discount_label: discount_label.unwrap_or(base.discount_label),
    discount_cents: discount_cents.unwrap_or(default_discount),
    payment_method: payment_method.unwrap_or(base.payment_method),
    ean13_code: ean13_code.unwrap_or(default_barcode),
    return_url: return_url.unwrap_or(default_url),
  }
  {
    template,
    paper,
    format,
    show_help,
    order,
    with_logo,
    open_drawer,
    beep_on_print,
  }
}

///|
/// Multi-line CLI usage/help text.
pub fn cli_usage() -> String {
  let lines = [
    "moon-escpos — dynamic apparel order -> ESC/POS byte stream & virtual preview",
    "", "Usage: moon-escpos [flags]", "", "Flags:", "  --help, -h                 Show this help text",
    "  --template sale|return|zreport   Receipt type (default sale)", "  --paper 58mm|80mm|<int>    Paper width preset or custom column count (default 80mm)",
    "  --format all|text|hex|disasm|svg|json", "                             Output mode (default all)",
    "  --store <s>                Store name header", "  --order-no <s>             Order number",
    "  --cashier <s>              Cashier name", "  --discount <yuan>          Discount amount in yuan, e.g. 60 or 60.00",
    "  --discount-label <s>       Discount line label", "  --payment <s>              Payment method label",
    "  --barcode <s>              EAN-13 (12 or 13 digits, empty disables)", "  --qr <s>                   Return-policy QR code URL (empty disables)",
    "  --order-json <json>        Sale, return or shift JSON for the selected template.",
    "                             Omit for demo data. Sale JSON takes priority over --item.",
    "  --logo                     Print brand logo raster above the store name",
    "  --open-drawer              Kick the cash drawer after cut (auto for 现金 payment)",
    "  --beep                     Sound a confirmation beep after cut", "  --item <spec>              Repeatable garment line; replaces demo items.",
    "                             Defaults to no discount unless --discount is set.",
    "                             4 fields: name,spec,qty,price_yuan (auto SKU ITEM-n)",
    "                             5 fields: sku,name,spec,qty,price_yuan", "", "Example:",
    "  moon-escpos --paper 58mm --format hex --item 羊毛大衣,驼色/M,1,899.00 --item JK-01,牛仔外套,蓝色/L,2,259.5",
  ]
  lines.join("\n")
}

///|
/// Run the full CLI pipeline over argument values (program name excluded).
/// Parse errors are reported gracefully together with the usage text.
pub fn run_cli_args(args : ArrayView[String]) -> String {
  match run_cli_args_result(args) {
    Ok(output) => output
    Err(message) => message
  }
}

///|
/// Separate printable output from CLI errors for callers that redirect stdout.
pub fn run_cli_args_result(args : ArrayView[String]) -> Result[String, String] {
  let cfg = parse_cli_args(args) catch {
    InvalidCliArg(msg) => return Err("error: \{msg}\n\n\{cli_usage()}")
  }
  if cfg.show_help {
    return Ok(cli_usage())
  }
  let receipt = cfg.build_receipt() catch {
    InvalidRetailData(msg) => return Err("error: \{msg}\n\n\{cli_usage()}")
  }
  let bytes = receipt.encode_escpos_checked() catch {
    InvalidEscposData(msg) => return Err("error: \{msg}\n\n\{cli_usage()}")
  }
  let output = match cfg.format {
    TextOnly => receipt.render_text()
    HexOnly => bytes_to_hex(bytes)
    DisasmOnly => disassemble_escpos(bytes)
    SvgOnly => receipt.render_svg()
    JsonOnly => receipt.to_json_string()
    All => {
      let sb = StringBuilder()
      sb.write_string("[1] Terminal Virtual Receipt Preview\n")
      sb.write_string(receipt.render_text())
      sb.write_string("\n[2] Printable ESC/POS Byte Stream\n")
      sb.write_string("byte count: \{bytes.length()}\n")
      sb.write_string(bytes_to_hex(bytes))
      sb.write_string("\n\nDisassembled command summary:\n")
      sb.write_string(disassemble_escpos(bytes))
      sb.write_string("\n[3] SVG & JSON Virtual Output Summary\n")
      sb.write_string("SVG length: \{receipt.render_svg().length()} chars\n")
      sb.write_string(
        "JSON length: \{receipt.to_json_string().length()} chars\n",
      )
      if cfg.template is Sale {
        sb.write_string(
          "Tip: pass repeatable --item name,spec,qty,price_yuan (or sku,name,spec,qty,price_yuan) to print your own garments.\n",
        )
      } else {
        sb.write_string(
          "Tip: pass --order-json with data for the selected template.\n",
        )
      }
      sb.to_string()
    }
  }
  Ok(output)
}
