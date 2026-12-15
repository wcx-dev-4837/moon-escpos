///|
fn failure(message : String) -> String {
  Json::object({ "error": Json::string(message) }).stringify()
}

///|
/// Browser entry point. Parse and build only once for all four representations.
#export_name("render")
pub fn render(template : String, paper : String, order : String) -> String {
  guard paper == "58mm" || paper == "80mm" else {
    return failure("请选择 58mm 或 80mm 纸宽")
  }
  let config = @escpos.parse_cli_args([
    "--template", template, "--paper", paper, "--order-json", order,
  ]) catch {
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
  let ops = receipt.ops.filter(fn(op) {
    match op {
      PulseDrawer(_, _, _) => false
      _ => true
    }
  })
  let hex = @escpos.bytes_to_hex(bytes)
  let print_hex = if ops.length() == receipt.ops.length() {
    hex
  } else {
    let printable : @escpos.Receipt = { ..receipt, ops, }
    let data = printable.encode_escpos_checked() catch {
      InvalidEscposData(message) => return failure(message)
    }
    @escpos.bytes_to_hex(data)
  }
  Json::object({
    "svg": Json::string(receipt.render_svg()),
    "text": Json::string(receipt.render_text()),
    "hex": Json::string(hex),
    "printHex": Json::string(print_hex),
    "disasm": Json::string(@escpos.disassemble_escpos(bytes)),
  }).stringify()
}
