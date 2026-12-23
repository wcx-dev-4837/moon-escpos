///|
/// Errors raised when decoding a receipt from malformed JSON.
#derive(Eq, Debug)
pub(all) suberror ReceiptJsonError {
  InvalidReceiptJson(String)
}

///|
fn paper_to_json(p : PaperWidth) -> Json {
  match p {
    Mm58 => { "kind": "mm58" }
    Mm80 => { "kind": "mm80" }
    Custom(_) => { "kind": "custom", "columns": @json.to_json(p.columns()) }
  }
}

///|
const MAX_RECEIPT_JSON_UNITS : Int32 = 4194304

///|
const MAX_RECEIPT_OPS : Int32 = 10000

///|
fn paper_from_json(j : Json) -> PaperWidth raise ReceiptJsonError {
  guard j is Object(map) else {
    raise InvalidReceiptJson("paper must be an object")
  }
  match map.get("kind") {
    Some(String("mm58")) => Mm58
    Some(String("mm80")) => Mm80
    Some(String("custom")) => {
      let cols : Int32 = field(map, "columns")
      guard cols >= MIN_PAPER_COLUMNS && cols <= MAX_PAPER_COLUMNS else {
        raise InvalidReceiptJson(
          "custom paper columns must be between \{MIN_PAPER_COLUMNS} and \{MAX_PAPER_COLUMNS}",
        )
      }
      Custom(cols)
    }
    _ => raise InvalidReceiptJson("unknown paper kind")
  }
}

///|
fn align_to_json(a : Align) -> Json {
  match a {
    Left => "left"
    Center => "center"
    Right => "right"
  }
}

///|
fn align_from_json(j : Json) -> Align raise ReceiptJsonError {
  match j {
    String("left") => Left
    String("center") => Center
    String("right") => Right
    _ => raise InvalidReceiptJson("invalid align value")
  }
}

///|
fn underline_to_json(m : UnderlineMode) -> Json {
  match m {
    NoUnderline => "none"
    Single => "single"
    Double => "double"
  }
}

///|
fn underline_from_json(j : Json) -> UnderlineMode raise ReceiptJsonError {
  match j {
    String("none") => NoUnderline
    String("single") => Single
    String("double") => Double
    _ => raise InvalidReceiptJson("invalid underline value")
  }
}

///|
fn cut_to_json(m : CutMode) -> Json {
  match m {
    Full => "full"
    Partial => "partial"
  }
}

///|
fn cut_from_json(j : Json) -> CutMode raise ReceiptJsonError {
  match j {
    String("full") => Full
    String("partial") => Partial
    _ => raise InvalidReceiptJson("invalid cut mode")
  }
}

///|
fn barcode_system_to_json(s : BarcodeSystem) -> Json {
  match s {
    Ean13 => "ean13"
    Ean8 => "ean8"
    UpcA => "upca"
    Itf => "itf"
    Code128 => "code128"
    Code39 => "code39"
  }
}

///|
fn barcode_system_from_json(j : Json) -> BarcodeSystem raise ReceiptJsonError {
  match j {
    String("ean13") => Ean13
    String("ean8") => Ean8
    String("upca") => UpcA
    String("itf") => Itf
    String("code128") => Code128
    String("code39") => Code39
    _ => raise InvalidReceiptJson("invalid barcode system")
  }
}

///|
fn qr_ec_to_json(l : QrEcLevel) -> Json {
  match l {
    L => "L"
    M => "M"
    Q => "Q"
    H => "H"
  }
}

///|
fn qr_ec_from_json(j : Json) -> QrEcLevel raise ReceiptJsonError {
  match j {
    String("L") => L
    String("M") => M
    String("Q") => Q
    String("H") => H
    _ => raise InvalidReceiptJson("invalid QR EC level")
  }
}

///|
fn drawer_pin_to_json(p : DrawerPin) -> Json {
  match p {
    Pin2 => 2.0
    Pin5 => 5.0
  }
}

///|
fn drawer_pin_from_json(j : Json) -> DrawerPin raise ReceiptJsonError {
  match j {
    Number(2.0, ..) => Pin2
    Number(5.0, ..) => Pin5
    _ => raise InvalidReceiptJson("invalid drawer pin (expected 2 or 5)")
  }
}

///|
fn raster_mode_to_json(m : RasterMode) -> Json {
  match m {
    Normal => "normal"
    DoubleWidth => "double_width"
    DoubleHeight => "double_height"
    Quadruple => "quadruple"
  }
}

///|
fn raster_mode_from_json(j : Json) -> RasterMode raise ReceiptJsonError {
  match j {
    String("normal") => Normal
    String("double_width") => DoubleWidth
    String("double_height") => DoubleHeight
    String("quadruple") => Quadruple
    _ => raise InvalidReceiptJson("invalid raster mode")
  }
}

///|
fn hex_nibble(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else {
    None
  }
}

///|
/// Decode a space-separated hex dump ("1B 40") back into bytes; accepts
/// upper/lowercase digits and rejects odd-length or non-hex tokens.
pub fn hex_to_bytes(hex : String) -> Bytes raise ReceiptJsonError {
  let buf = Buffer()
  for token in hex.split(" ") {
    if token.length() == 0 {
      continue
    }
    guard token.length() == 2 &&
      token.get_char(0) is Some(a) &&
      hex_nibble(a) is Some(hi) &&
      token.get_char(1) is Some(b) &&
      hex_nibble(b) is Some(lo) else {
      raise InvalidReceiptJson("invalid hex byte: \"\{token}\"")
    }
    buf.write_byte((hi * 16 + lo).to_byte())
  }
  buf.to_bytes()
}

///|
fn op_to_json(op : ReceiptOp) -> Json {
  match op {
    Init => { "op": "init" }
    SetAlign(a) => { "op": "set_align", "align": align_to_json(a) }
    SetBold(on) => { "op": "set_bold", "on": Json::boolean(on) }
    SetUnderline(m) => { "op": "set_underline", "mode": underline_to_json(m) }
    SetInvert(on) => { "op": "set_invert", "on": Json::boolean(on) }
    SetScale(w, h) =>
      {
        "op": "set_scale",
        "width": @json.to_json(w),
        "height": @json.to_json(h),
      }
    ResetStyle => { "op": "reset_style" }
    TextLine(s) => { "op": "text_line", "text": Json::string(s) }
    Divider(c) => { "op": "divider", "char": Json::string(c.to_string()) }
    KvLine(l, r) =>
      { "op": "kv_line", "left": Json::string(l), "right": Json::string(r) }
    Row3(name, qty, price) =>
      {
        "op": "row3",
        "name": Json::string(name),
        "qty": Json::string(qty),
        "price": Json::string(price),
      }
    Row4(name, unit_price, qty, price) =>
      {
        "op": "row4",
        "name": Json::string(name),
        "unit_price": Json::string(unit_price),
        "qty": Json::string(qty),
        "price": Json::string(price),
      }
    Barcode(sys, data, height) =>
      {
        "op": "barcode",
        "system": barcode_system_to_json(sys),
        "data": Json::string(data),
        "height": @json.to_json(height),
      }
    QrCode(data, size, ec) =>
      {
        "op": "qr_code",
        "data": Json::string(data),
        "size": @json.to_json(size),
        "ec": qr_ec_to_json(ec),
      }
    Feed(n) => { "op": "feed", "lines": @json.to_json(n) }
    Cut(m) => { "op": "cut", "mode": cut_to_json(m) }
    PulseDrawer(pin, on_ms, off_ms) =>
      {
        "op": "pulse_drawer",
        "pin": drawer_pin_to_json(pin),
        "on_ms": @json.to_json(on_ms),
        "off_ms": @json.to_json(off_ms),
      }
    Beep(count, dur) =>
      {
        "op": "beep",
        "count": @json.to_json(count),
        "duration": @json.to_json(dur),
      }
    RasterImage(bmp, mode) =>
      {
        "op": "raster_image",
        "mode": raster_mode_to_json(mode),
        "width": @json.to_json(bmp.width),
        "height": @json.to_json(bmp.height),
        "data_hex": Json::string(bytes_to_hex(bmp.data)),
      }
    SelectCodePage(page) =>
      { "op": "select_code_page", "page": @json.to_json(page) }
    SetChineseMode(on) => { "op": "set_chinese_mode", "on": Json::boolean(on) }
  }
}

///|
fn obj_field(
  map : Map[String, Json],
  key : String,
) -> Json raise ReceiptJsonError {
  match map.get(key) {
    Some(v) => v
    None => raise InvalidReceiptJson("missing field: \{key}")
  }
}

///|
fn[T : @json.FromJson] field(
  map : Map[String, Json],
  key : String,
) -> T raise ReceiptJsonError {
  let value = obj_field(map, key)
  @json.from_json(value) catch {
    err => raise InvalidReceiptJson("invalid field \{key}: \{err}")
  }
}

///|
fn op_from_json(j : Json) -> ReceiptOp raise ReceiptJsonError {
  guard j is Object(map) else {
    raise InvalidReceiptJson("operation must be an object")
  }
  let tag : String = field(map, "op")
  match tag {
    "init" => Init
    "set_align" => SetAlign(align_from_json(obj_field(map, "align")))
    "set_bold" => SetBold(field(map, "on"))
    "set_underline" => SetUnderline(underline_from_json(obj_field(map, "mode")))
    "set_invert" => SetInvert(field(map, "on"))
    "set_scale" => SetScale(field(map, "width"), field(map, "height"))
    "reset_style" => ResetStyle
    "text_line" => TextLine(field(map, "text"))
    "divider" => {
      let s : String = field(map, "char")
      guard s.char_length_eq(1) && s.get_char(0) is Some(ch) else {
        raise InvalidReceiptJson("divider char must be exactly one character")
      }
      Divider(ch)
    }
    "kv_line" => KvLine(field(map, "left"), field(map, "right"))
    "row3" => Row3(field(map, "name"), field(map, "qty"), field(map, "price"))
    "row4" =>
      Row4(
        field(map, "name"),
        field(map, "unit_price"),
        field(map, "qty"),
        field(map, "price"),
      )
    "barcode" =>
      Barcode(
        barcode_system_from_json(obj_field(map, "system")),
        field(map, "data"),
        field(map, "height"),
      )
    "qr_code" =>
      QrCode(
        field(map, "data"),
        field(map, "size"),
        qr_ec_from_json(obj_field(map, "ec")),
      )
    "feed" => Feed(field(map, "lines"))
    "cut" => Cut(cut_from_json(obj_field(map, "mode")))
    "pulse_drawer" =>
      PulseDrawer(
        drawer_pin_from_json(obj_field(map, "pin")),
        field(map, "on_ms"),
        field(map, "off_ms"),
      )
    "beep" => Beep(field(map, "count"), field(map, "duration"))
    "raster_image" => {
      let mode = raster_mode_from_json(obj_field(map, "mode"))
      let width = field(map, "width")
      let height = field(map, "height")
      let data = hex_to_bytes(field(map, "data_hex"))
      let bmp = MonoBitmap::from_packed_bytes(width, height, data) catch {
        InvalidBitmap(msg) => raise InvalidReceiptJson(msg)
      }
      RasterImage(bmp, mode)
    }
    "select_code_page" => {
      let page : Int32 = field(map, "page")
      guard page >= 0 && page <= 255 else {
        raise InvalidReceiptJson("code page must be between 0 and 255")
      }
      SelectCodePage(page)
    }
    "set_chinese_mode" => SetChineseMode(field(map, "on"))
    _ => raise InvalidReceiptJson("unknown operation tag")
  }
}

///|
/// Serialize a receipt document to a lossless JSON tree.
pub fn receipt_to_json(receipt : Receipt) -> Json {
  {
    "version": 1,
    "paper": paper_to_json(receipt.paper_width()),
    "ops": Json::array(receipt.operations().map(op_to_json)),
  }
}

///|
/// Method form of the receipt-to-JSON serializer.
pub fn Receipt::to_json(self : Receipt) -> Json {
  receipt_to_json(self)
}

///|
/// Serialize a receipt to a pretty-printed JSON string (2-space indent).
pub fn receipt_to_json_string(receipt : Receipt) -> String {
  receipt.to_json().stringify(indent=2)
}

///|
/// Method form of the pretty-printed JSON serializer.
pub fn Receipt::to_json_string(self : Receipt) -> String {
  receipt_to_json_string(self)
}

///|
/// Decode a receipt from a JSON tree produced by `receipt_to_json`.
pub fn receipt_from_json(j : Json) -> Receipt raise ReceiptJsonError {
  guard j is Object(map) else {
    raise InvalidReceiptJson("receipt must be an object")
  }
  match map.get("version") {
    None | Some(Number(1.0, ..)) => ()
    _ => raise InvalidReceiptJson("unsupported receipt JSON version")
  }
  let paper = paper_from_json(obj_field(map, "paper"))
  guard obj_field(map, "ops") is Array(arr) else {
    raise InvalidReceiptJson("ops must be an array")
  }
  guard arr.length() <= MAX_RECEIPT_OPS else {
    raise InvalidReceiptJson(
      "receipt operations exceed budget (\{MAX_RECEIPT_OPS})",
    )
  }
  { paper, ops: arr.map(op_from_json), }
}

///|
/// Parse and decode a receipt from a JSON string.
pub fn receipt_from_json_string(raw : String) -> Receipt raise ReceiptJsonError {
  guard raw.length() <= MAX_RECEIPT_JSON_UNITS else {
    raise InvalidReceiptJson(
      "receipt JSON exceeds size budget (\{MAX_RECEIPT_JSON_UNITS} code units)",
    )
  }
  receipt_from_json(parse_integer_json(raw))
}

///|
/// The JSON parser already checked syntax. Count decimal places, cancelling
/// trailing zeroes, before applying the exponent. Never expand powers of ten.
fn integral_literal(raw : String) -> Bool {
  let mut fractional = false
  let mut decimals = 0
  let mut zeros = 0
  let mut nonzero = false
  let mut exponent = 0
  let mut in_exponent = false
  let mut negative = false
  for c in raw {
    if in_exponent {
      if c == '-' {
        negative = true
      } else if c != '+' && exponent < 100000000 {
        exponent = exponent * 10 + (c.to_int() - 48)
      }
    } else if c == 'e' || c == 'E' {
      in_exponent = true
    } else if c == '.' {
      fractional = true
    } else if c != '-' {
      if fractional {
        decimals += 1
      }
      if c == '0' {
        zeros += 1
      } else {
        nonzero = true
        zeros = 0
      }
    }
  }
  let shift = if negative { -exponent } else { exponent }
  !nonzero || shift >= decimals - zeros
}

///|
fn check_integer_numbers(value : Json) -> Unit raise ReceiptJsonError {
  match value {
    Number(n, repr=Some(raw)) => {
      guard n >= -9007199254740991.0 &&
        n <= 9007199254740991.0 &&
        integral_literal(raw) else {
        raise InvalidReceiptJson("expected exact safe integer in JSON")
      }
    }
    Array(items) =>
      for item in items {
        check_integer_numbers(item)
      }
    Object(fields) =>
      for _, item in fields {
        check_integer_numbers(item)
      }
    _ => ()
  }
}

///|
/// Parse order, receipt or backup JSON. All numeric fields must be exact
/// integers in the safe range shared by MoonBit and browser clients.
pub fn parse_integer_json(raw : String) -> Json raise ReceiptJsonError {
  let value = @json.parse(
    raw,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    err => raise InvalidReceiptJson(err.to_string())
  }
  check_integer_numbers(value)
  value
}
