///|
fn failure(message : String) -> String {
  Json::object({ "error": Json::string(message) }).stringify()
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
  guard paper == "58mm" || paper == "80mm" else {
    return failure("请选择 58mm 或 80mm 纸宽")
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
    InvalidCliArg(message) => return failure(message)
  }
  let receipt = config.build_receipt() catch {
    InvalidRetailData(message) => return failure(message)
  }
  let bytes = receipt.encode_escpos_checked() catch {
    InvalidEscposData(message) => return failure(message)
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
  let _ = @json.parse(raw, reject_duplicate_keys=true) catch {
    _ => return false
  }
  true
}
