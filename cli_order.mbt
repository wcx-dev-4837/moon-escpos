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
fn parse_decimal_digits(s : String) -> Int32? {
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
  let chars = s.to_array()
  let n = chars.length()
  let mut i = 0
  let mut negative = false
  if n > 0 && (chars[0] == '-' || chars[0] == '+') {
    negative = chars[0] == '-'
    i = 1
  }
  let mut yuan = 0
  let mut int_digits = 0
  while i < n && chars[i] >= '0' && chars[i] <= '9' {
    yuan = yuan * 10 + (chars[i].to_int() - '0'.to_int())
    guard yuan <= 21474836 else {
      raise InvalidCliArg("price out of range: \"\{s}\"")
    }
    int_digits += 1
    i += 1
  }
  let mut cents = 0
  let mut frac_digits = 0
  if i < n {
    guard chars[i] == '.' else {
      raise InvalidCliArg("invalid price: \"\{s}\"")
    }
    i += 1
    while i < n && frac_digits < 2 && chars[i] >= '0' && chars[i] <= '9' {
      cents = cents * 10 + (chars[i].to_int() - '0'.to_int())
      frac_digits += 1
      i += 1
    }
    guard i == n && frac_digits >= 1 && frac_digits <= 2 else {
      raise InvalidCliArg(
        "price \"\{s}\" must have one or two decimal digits after '.'",
      )
    }
    if frac_digits == 1 {
      cents *= 10
    }
  }
  guard int_digits > 0 || frac_digits > 0 else {
    raise InvalidCliArg("invalid price: \"\{s}\"")
  }
  let magnitude = yuan.to_int64() * 100L + cents.to_int64()
  let total = if negative { -magnitude } else { magnitude }
  guard total >= -2147483648L && total <= 2147483647L else {
    raise InvalidCliArg("price out of range: \"\{s}\"")
  }
  total.to_int()
}

///|
fn split_commas(s : String) -> Array[String] {
  let parts : Array[String] = []
  let sb = StringBuilder()
  for c in s {
    if c == ',' {
      parts.push(sb.to_string())
      sb.reset()
    } else {
      sb.write_char(c)
    }
  }
  parts.push(sb.to_string())
  parts
}

///|
fn trim_ascii_spaces(s : String) -> String {
  let chars = s.to_array()
  let n = chars.length()
  let mut start = 0
  let mut end_ = n
  while start < end_ && chars[start] == ' ' {
    start += 1
  }
  while end_ > start && chars[end_ - 1] == ' ' {
    end_ -= 1
  }
  let sb = StringBuilder()
  for i in start..<end_ {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

///|
/// Parse a comma-separated item spec: either 4 fields
/// `name,spec,qty,price_yuan` (auto SKU `ITEM-{index}`) or 5 fields
/// `sku,name,spec,qty,price_yuan`.
pub fn parse_item_spec(
  spec : String,
  index : Int32,
) -> ApparelItem raise CliParseError {
  let fields = split_commas(spec)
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
  let name = trim_ascii_spaces(name)
  let item_spec = trim_ascii_spaces(item_spec)
  let sku = trim_ascii_spaces(sku)
  guard name.length() > 0 && item_spec.length() > 0 && sku.length() > 0 else {
    raise InvalidCliArg("--item has an empty sku/name/spec field: \"\{spec}\"")
  }
  guard parse_decimal_digits(trim_ascii_spaces(qty_str)) is Some(qty) && qty > 0 else {
    raise InvalidCliArg("--item qty must be a positive integer: \"\{spec}\"")
  }
  let cents = parse_price_to_cents(trim_ascii_spaces(price_str)) catch {
    InvalidCliArg(_) =>
      raise InvalidCliArg("--item price must be a yuan amount: \"\{spec}\"")
  }
  guard cents >= 0 else {
    raise InvalidCliArg("--item price must be nonnegative: \"\{spec}\"")
  }
  { sku, name, spec: item_spec, qty, unit_price_cents: cents, }
}

///|
fn item_to_json(item : ApparelItem) -> Json {
  Json::object({
    "sku": Json::string(item.sku),
    "name": Json::string(item.name),
    "spec": Json::string(item.spec),
    "qty": Json::number(item.qty.to_double()),
    "unit_price_cents": Json::number(item.unit_price_cents.to_double()),
  })
}

///|
fn cli_field_str(
  map : Map[String, Json],
  key : String,
) -> String raise CliParseError {
  guard map.get(key) is Some(String(s)) else {
    raise InvalidCliArg("order json field \{key} must be a string")
  }
  s
}

///|
fn cli_field_int(
  map : Map[String, Json],
  key : String,
) -> Int32 raise CliParseError {
  guard map.get(key) is Some(value) else {
    raise InvalidCliArg("missing order json field \{key}")
  }
  @json.from_json(value) catch {
    _ => raise InvalidCliArg("order json field \{key} must be a 32-bit integer")
  }
}

///|
fn item_from_json(j : Json) -> ApparelItem raise CliParseError {
  guard j is Object(map) else {
    raise InvalidCliArg("order json item must be an object")
  }
  let qty = cli_field_int(map, "qty")
  guard qty > 0 else {
    raise InvalidCliArg("order json item qty must be positive")
  }
  {
    sku: cli_field_str(map, "sku"),
    name: cli_field_str(map, "name"),
    spec: cli_field_str(map, "spec"),
    qty,
    unit_price_cents: cli_field_int(map, "unit_price_cents"),
  }
}

///|
/// Serialize an apparel order to a lossless JSON tree.
pub fn order_to_json(order : ApparelOrder) -> Json {
  let items : Array[Json] = []
  for item in order.items {
    items.push(item_to_json(item))
  }
  Json::object({
    "store_name": Json::string(order.store_name),
    "order_no": Json::string(order.order_no),
    "cashier": Json::string(order.cashier),
    "items": Json::array(items),
    "discount_label": Json::string(order.discount_label),
    "discount_cents": Json::number(order.discount_cents.to_double()),
    "payment_method": Json::string(order.payment_method),
    "return_url": Json::string(order.return_url),
    "ean13_code": Json::string(order.ean13_code),
  })
}

///|
/// Decode an apparel order from a JSON string produced by `order_to_json`.
pub fn order_from_json_string(raw : String) -> ApparelOrder raise CliParseError {
  let j = @json.parse(raw) catch {
    err => raise InvalidCliArg("invalid order json: \{err}")
  }
  guard j is Object(map) else {
    raise InvalidCliArg("order json must be an object")
  }
  guard map.get("items") is Some(Array(arr)) else {
    raise InvalidCliArg("order json items must be an array")
  }
  let items : Array[ApparelItem] = []
  for item_json in arr {
    items.push(item_from_json(item_json))
  }
  {
    store_name: cli_field_str(map, "store_name"),
    order_no: cli_field_str(map, "order_no"),
    cashier: cli_field_str(map, "cashier"),
    items,
    discount_label: cli_field_str(map, "discount_label"),
    discount_cents: cli_field_int(map, "discount_cents"),
    payment_method: cli_field_str(map, "payment_method"),
    return_url: cli_field_str(map, "return_url"),
    ean13_code: cli_field_str(map, "ean13_code"),
  }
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
      guard parse_decimal_digits(s) is Some(cols) && cols > 0 else {
        raise InvalidCliArg(
          "--paper expects 58mm, 80mm or an integer column count; got \"\{s}\"",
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
  while i < n {
    let arg = args[i]
    if arg == "--help" || arg == "-h" {
      show_help = true
      i += 1
      continue
    }
    if arg == "--logo" {
      with_logo = true
      i += 1
      continue
    }
    if arg == "--open-drawer" {
      open_drawer = true
      i += 1
      continue
    }
    if arg == "--beep" {
      beep_on_print = true
      i += 1
      continue
    }
    guard i + 1 < n && !args[i + 1].has_prefix("--") && args[i + 1] != "-h" else {
      raise InvalidCliArg("missing value for flag \{arg}")
    }
    let value = args[i + 1]
    match arg {
      "--template" => template_name = value
      "--paper" => paper = parse_paper_arg(value)
      "--format" => format = parse_format_arg(value)
      "--store" => store_name = Some(value)
      "--order-no" => order_no = Some(value)
      "--cashier" => cashier = Some(value)
      "--discount" => {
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
      "--discount-label" => discount_label = Some(value)
      "--payment" => payment_method = Some(value)
      "--barcode" => ean13_code = Some(value)
      "--qr" => return_url = Some(value)
      "--order-json" => raw_order = Some(value)
      "--item" =>
        custom_items.push(parse_item_spec(value, custom_items.length() + 1))
      _ => raise InvalidCliArg("unknown flag: \{arg}")
    }
    i += 2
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
  let replace_demo = raw_order is None && custom_items.length() > 0
  let order : ApparelOrder = {
    store_name: store_name.unwrap_or(base.store_name),
    order_no: order_no.unwrap_or(base.order_no),
    cashier: cashier.unwrap_or(base.cashier),
    items: if replace_demo {
      custom_items
    } else {
      base.items
    },
    discount_label: discount_label.unwrap_or(base.discount_label),
    discount_cents: discount_cents.unwrap_or(
      if replace_demo {
        0
      } else {
        base.discount_cents
      },
    ),
    payment_method: payment_method.unwrap_or(base.payment_method),
    ean13_code: ean13_code.unwrap_or(base.ean13_code),
    return_url: return_url.unwrap_or(base.return_url),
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
  let sb = StringBuilder()
  for i, line in lines {
    if i > 0 {
      sb.write_char('\n')
    }
    sb.write_string(line)
  }
  sb.to_string()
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
