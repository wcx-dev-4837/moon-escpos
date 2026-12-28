///|
fn failure(message : String) -> String {
  Json::object({ "error": Json::string(message) }).stringify()
}

///|
// Ledger validation must check the same order and bytes as printing,
// without rendering SVG, QR matrices or disassembly for every past sale.
fn compile_order(
  template : String,
  paper : String,
  order : String,
  with_logo : Bool,
  beep_on_print : Bool,
) -> Result[(@escpos.Receipt, Bytes), String] {
  guard paper == "58mm" || paper == "80mm" else {
    return Err("请选择 58mm 或 80mm 纸宽")
  }
  let args : Array[String] = [
    "--template", template, "--paper", paper, "--order-json", order,
  ]
  if with_logo {
    args.push("--logo")
  }
  if beep_on_print {
    args.push("--beep")
  }
  let config = @escpos.parse_cli_args(args[:]) catch {
    InvalidCliArg(message) => return Err(message)
  }
  let receipt = config.build_receipt() catch {
    InvalidRetailData(message) => return Err(message)
  }
  let bytes = receipt.encode_escpos_checked() catch {
    InvalidEscposData(message) => return Err(message)
  }
  Ok((receipt, bytes))
}

///|
/// Browser entry point with optional peripheral toggles (`--logo` and `--beep`).
#export_name("renderWithOptions")
pub fn render_with_options(
  template : String,
  paper : String,
  order : String,
  with_logo : Bool,
  beep_on_print : Bool,
) -> String {
  let (receipt, bytes) = match
    compile_order(template, paper, order, with_logo, beep_on_print) {
    Ok(pair) => pair
    Err(message) => return failure(message)
  }
  // Reprints must never open a cash drawer. Filter operations before encoding
  // so a QR payload cannot be mistaken for an ESC/POS command.
  let hex = @escpos.bytes_to_hex(bytes)
  let is_drawer = (op : @escpos.ReceiptOp) => op is PulseDrawer(_, _, _)
  let print_hex = if receipt.ops.any(is_drawer) {
    let ops = receipt.ops.filter(op => !is_drawer(op))
    let printable : @escpos.Receipt = { ..receipt, ops, }
    let data = printable.encode_escpos_checked() catch {
      InvalidEscposData(message) => return failure(message)
    }
    @escpos.bytes_to_hex(data)
  } else {
    hex
  }
  Json::object({
    "svg": Json::string(receipt.render_svg()),
    "text": Json::string(receipt.render_text()),
    "hex": Json::string(hex),
    "printHex": Json::string(print_hex),
    "disasm": Json::string(@escpos.disassemble_escpos(bytes)),
  }).stringify()
}

///|
/// Default browser entry point. Parse and build once for all four representations.
#export_name("render")
pub fn render(template : String, paper : String, order : String) -> String {
  render_with_options(template, paper, order, false, false)
}

///|
/// Check the entire file before JS parsing can silently discard duplicate keys.
#export_name("isStrictJson")
pub fn is_strict_json(raw : String) -> Bool {
  let _ = @escpos.parse_integer_json(raw) catch { _ => return false }
  true
}

///|
fn parse_flexible_hex(raw : String) -> Bytes raise @escpos.ReceiptJsonError {
  let compact = raw
    .replace_all(old=" ", new="")
    .replace_all(old="\n", new="")
    .replace_all(old="\r", new="")
    .replace_all(old="\t", new="")
  if compact.is_empty() {
    return b""
  }
  guard compact.length() % 2 == 0 else {
    raise @escpos.InvalidReceiptJson("hex input must have even length")
  }
  let spaced = StringBuilder()
  let mut i = 0
  while i < compact.length() {
    if i > 0 {
      spaced.write_char(' ')
    }
    spaced.write_substring(compact, i, 2)
    i += 2
  }
  @escpos.hex_to_bytes(spaced.to_string())
}

///|
fn event_to_json(ev : @escpos.DecodedEvent) -> Json {
  match ev {
    EvInit => { "kind": "init" }
    EvAlign(a) => { "kind": "align", "value": Json::string("\{a}") }
    EvBold(on) => { "kind": "bold", "on": Json::boolean(on) }
    EvUnderline(m) => { "kind": "underline", "mode": Json::string("\{m}") }
    EvInvert(on) => { "kind": "invert", "on": Json::boolean(on) }
    EvScale(w, h) =>
      { "kind": "scale", "width": @json.to_json(w), "height": @json.to_json(h) }
    EvFeed(n) => { "kind": "feed", "lines": @json.to_json(n) }
    EvCut(m) => { "kind": "cut", "mode": Json::string("\{m}") }
    EvBarcodeHeight(h) =>
      { "kind": "barcode_height", "height": @json.to_json(h) }
    EvBarcode(sys, data) =>
      {
        "kind": "barcode",
        "system": Json::string("\{sys}"),
        "data": Json::string(data),
      }
    EvQrModel(model) => { "kind": "qr_model", "model": @json.to_json(model) }
    EvQrSize(size) => { "kind": "qr_size", "size": @json.to_json(size) }
    EvQrEc(ec) => { "kind": "qr_ec", "level": Json::string("\{ec}") }
    EvQrStore(data) => { "kind": "qr_store", "data": Json::string(data) }
    EvQrPrint => { "kind": "qr_print" }
    EvTextLine(line) => { "kind": "text", "text": Json::string(line) }
    EvPulseDrawer(pin, on_ms, off_ms) =>
      {
        "kind": "pulse_drawer",
        "pin": Json::string("\{pin}"),
        "on_ms": @json.to_json(on_ms),
        "off_ms": @json.to_json(off_ms),
      }
    EvBeep(count, dur) =>
      {
        "kind": "beep",
        "count": @json.to_json(count),
        "duration": @json.to_json(dur),
      }
    EvRasterImage(mode, wb, h, raw) =>
      {
        "kind": "raster_image",
        "mode": Json::string("\{mode}"),
        "width_bytes": @json.to_json(wb),
        "height": @json.to_json(h),
        "hex": Json::string(@escpos.bytes_to_hex(raw)),
      }
    EvCodePage(page) => { "kind": "code_page", "page": @json.to_json(page) }
    EvChineseMode(on) => { "kind": "chinese_mode", "on": Json::boolean(on) }
    EvUnknown(bytes) => { "kind": "unknown", "bytes": @json.to_json(bytes) }
  }
}

///|
fn protocol_dispatch(raw : String) -> Json raise {
  let req = @escpos.parse_integer_json(raw)
  guard req is Object(map) else {
    fail("protocol request must be a JSON object")
  }
  guard map.get("protocol") is Some(String("moon-escpos/1")) else {
    fail("unsupported protocol version (expected moon-escpos/1)")
  }
  guard map.get("op") is Some(String(op)) else {
    fail("missing string op field")
  }
  let result : Json = match op {
    "encode_receipt" => {
      guard map.get("receipt") is Some(receipt_json) else {
        fail("missing receipt object")
      }
      let receipt = @escpos.receipt_from_json(receipt_json)
      let bytes = receipt.encode_escpos_checked()
      let events = @escpos.inspect_escpos(bytes)
      {
        "hex": Json::string(@escpos.bytes_to_hex(bytes)),
        "disasm": Json::string(@escpos.disassemble_escpos(bytes)),
        "svg": Json::string(receipt.render_svg()),
        "text": Json::string(receipt.render_text()),
        "events": Json::array(events.map(event_to_json)),
      }
    }
    "inspect_hex" => {
      guard map.get("hex") is Some(String(hex_str)) else {
        fail("missing hex string")
      }
      let bytes = parse_flexible_hex(hex_str)
      let events = @escpos.inspect_escpos(bytes)
      {
        "disasm": Json::string(@escpos.disassemble_escpos(bytes)),
        "events": Json::array(events.map(event_to_json)),
      }
    }
    "prorate" => {
      guard map.get("order") is Some(order_json) else {
        fail("missing order object")
      }
      let order : @escpos.ApparelOrder = @json.from_json(order_json)
      let lines = @retail.allocate_sale_discount(order)
      let out : Map[String, Json] = Map([
        ("lines", @json.ToJson::to_json(lines)),
      ])
      if map.get("returning") is Some(ret_json) {
        let returning : Array[@escpos.ApparelItem] = @json.from_json(ret_json)
        let prior : Array[@escpos.ApparelItem] = match
          map.get("already_returned") {
          Some(p) => @json.from_json(p)
          None => []
        }
        let refundable = @retail.plan_refundable_cents(
          order,
          prior,
          returning,
          fold=browser_lower,
        )
        out["refundable_cents"] = Json::string(refundable.to_string())
      }
      Json::object(out)
    }
    _ => fail("unknown protocol op: \{op}")
  }
  { "protocol": "moon-escpos/1", "result": result }
}

///|
/// Versioned JSON interchange contract (`moon-escpos/1`) for cross-language
/// differential verification against independent ESC/POS, barcode, QR, and
/// decimal accounting reference implementations.
#export_name("protocol")
pub fn protocol(raw : String) -> String {
  protocol_dispatch(raw).stringify() catch {
    err => failure(err.to_string())
  }
}
