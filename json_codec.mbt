///|
/// Errors raised when decoding a receipt from malformed JSON.
#derive(Eq, Debug)
pub(all) suberror ReceiptJsonError {
  InvalidReceiptJson(String)
}

///|
fn paper_to_json(p : PaperWidth) -> Json {
  match p {
    Mm58 => Json::object({ "kind": Json::string("mm58") })
    Mm80 => Json::object({ "kind": Json::string("mm80") })
    Custom(cols) =>
      Json::object({
        "kind": Json::string("custom"),
        "columns": Json::number(cols.to_double()),
      })
  }
}

///|
fn paper_from_json(j : Json) -> PaperWidth raise ReceiptJsonError {
  guard j is Object(map) else {
    raise InvalidReceiptJson("paper must be an object")
  }
  match map.get("kind") {
    Some(String("mm58")) => Mm58
    Some(String("mm80")) => Mm80
    Some(String("custom")) => Custom(field_int(map, "columns"))
    _ => raise InvalidReceiptJson("unknown paper kind")
  }
}

///|
fn align_to_json(a : Align) -> Json {
  Json::string(
    match a {
      Left => "left"
      Center => "center"
      Right => "right"
    },
  )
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
  Json::string(
    match m {
      NoUnderline => "none"
      Single => "single"
      Double => "double"
    },
  )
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
  Json::string(
    match m {
      Full => "full"
      Partial => "partial"
    },
  )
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
  Json::string(
    match s {
      Ean13 => "ean13"
      Code128 => "code128"
      Code39 => "code39"
    },
  )
}

///|
fn barcode_system_from_json(j : Json) -> BarcodeSystem raise ReceiptJsonError {
  match j {
    String("ean13") => Ean13
    String("code128") => Code128
    String("code39") => Code39
    _ => raise InvalidReceiptJson("invalid barcode system")
  }
}

///|
fn qr_ec_to_json(l : QrEcLevel) -> Json {
  Json::string(
    match l {
      L => "L"
      M => "M"
      Q => "Q"
      H => "H"
    },
  )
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
  Json::number(
    match p {
      Pin2 => 2.0
      Pin5 => 5.0
    },
  )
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
  Json::string(
    match m {
      Normal => "normal"
      DoubleWidth => "double_width"
      DoubleHeight => "double_height"
      Quadruple => "quadruple"
    },
  )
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
    let chars = token.to_array()
    guard chars.length() == 2 else {
      raise InvalidReceiptJson("invalid hex byte: \"\{token}\"")
    }
    let hi = match hex_nibble(chars[0]) {
      Some(v) => v
      None => raise InvalidReceiptJson("invalid hex digit in \"\{token}\"")
    }
    let lo = match hex_nibble(chars[1]) {
      Some(v) => v
      None => raise InvalidReceiptJson("invalid hex digit in \"\{token}\"")
    }
    buf.write_byte((hi * 16 + lo).to_byte())
  }
  buf.to_bytes()
}

///|
fn op_to_json(op : ReceiptOp) -> Json {
  match op {
    Init => Json::object({ "op": Json::string("init") })
    SetAlign(a) =>
      Json::object({
        "op": Json::string("set_align"),
        "align": align_to_json(a),
      })
    SetBold(on) =>
      Json::object({ "op": Json::string("set_bold"), "on": Json::boolean(on) })
    SetUnderline(m) =>
      Json::object({
        "op": Json::string("set_underline"),
        "mode": underline_to_json(m),
      })
    SetInvert(on) =>
      Json::object({ "op": Json::string("set_invert"), "on": Json::boolean(on) })
    SetScale(w, h) =>
      Json::object({
        "op": Json::string("set_scale"),
        "width": Json::number(w.to_double()),
        "height": Json::number(h.to_double()),
      })
    ResetStyle => Json::object({ "op": Json::string("reset_style") })
    TextLine(s) =>
      Json::object({ "op": Json::string("text_line"), "text": Json::string(s) })
    Divider(c) =>
      Json::object({
        "op": Json::string("divider"),
        "char": Json::string(c.to_string()),
      })
    KvLine(l, r) =>
      Json::object({
        "op": Json::string("kv_line"),
        "left": Json::string(l),
        "right": Json::string(r),
      })
    Row3(name, qty, price) =>
      Json::object({
        "op": Json::string("row3"),
        "name": Json::string(name),
        "qty": Json::string(qty),
        "price": Json::string(price),
      })
    Row4(name, unit_price, qty, price) =>
      Json::object({
        "op": Json::string("row4"),
        "name": Json::string(name),
        "unit_price": Json::string(unit_price),
        "qty": Json::string(qty),
        "price": Json::string(price),
      })
    Barcode(sys, data, height) =>
      Json::object({
        "op": Json::string("barcode"),
        "system": barcode_system_to_json(sys),
        "data": Json::string(data),
        "height": Json::number(height.to_double()),
      })
    QrCode(data, size, ec) =>
      Json::object({
        "op": Json::string("qr_code"),
        "data": Json::string(data),
        "size": Json::number(size.to_double()),
        "ec": qr_ec_to_json(ec),
      })
    Feed(n) =>
      Json::object({
        "op": Json::string("feed"),
        "lines": Json::number(n.to_double()),
      })
    Cut(m) =>
      Json::object({ "op": Json::string("cut"), "mode": cut_to_json(m) })
    PulseDrawer(pin, on_ms, off_ms) =>
      Json::object({
        "op": Json::string("pulse_drawer"),
        "pin": drawer_pin_to_json(pin),
        "on_ms": Json::number(on_ms.to_double()),
        "off_ms": Json::number(off_ms.to_double()),
      })
    Beep(count, dur) =>
      Json::object({
        "op": Json::string("beep"),
        "count": Json::number(count.to_double()),
        "duration": Json::number(dur.to_double()),
      })
    RasterImage(bmp, mode) =>
      Json::object({
        "op": Json::string("raster_image"),
        "mode": raster_mode_to_json(mode),
        "width": Json::number(bmp.width.to_double()),
        "height": Json::number(bmp.height.to_double()),
        "data_hex": Json::string(bytes_to_hex(bmp.data)),
      })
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
fn field_str(
  map : Map[String, Json],
  key : String,
) -> String raise ReceiptJsonError {
  guard obj_field(map, key) is String(s) else {
    raise InvalidReceiptJson("field \{key} must be a string")
  }
  s
}

///|
fn field_int(
  map : Map[String, Json],
  key : String,
) -> Int32 raise ReceiptJsonError {
  let value = obj_field(map, key)
  @json.from_json(value) catch {
    _ => raise InvalidReceiptJson("field \{key} must be a 32-bit integer")
  }
}

///|
fn field_bool(
  map : Map[String, Json],
  key : String,
) -> Bool raise ReceiptJsonError {
  match obj_field(map, key) {
    True => true
    False => false
    _ => raise InvalidReceiptJson("field \{key} must be a boolean")
  }
}

///|
fn op_from_json(j : Json) -> ReceiptOp raise ReceiptJsonError {
  guard j is Object(map) else {
    raise InvalidReceiptJson("operation must be an object")
  }
  match map.get("op") {
    Some(String("init")) => Init
    Some(String("set_align")) =>
      SetAlign(align_from_json(obj_field(map, "align")))
    Some(String("set_bold")) => SetBold(field_bool(map, "on"))
    Some(String("set_underline")) =>
      SetUnderline(underline_from_json(obj_field(map, "mode")))
    Some(String("set_invert")) => SetInvert(field_bool(map, "on"))
    Some(String("set_scale")) =>
      SetScale(field_int(map, "width"), field_int(map, "height"))
    Some(String("reset_style")) => ResetStyle
    Some(String("text_line")) => TextLine(field_str(map, "text"))
    Some(String("divider")) => {
      let s = field_str(map, "char")
      let chars = s.to_array()
      guard chars.length() == 1 else {
        raise InvalidReceiptJson("divider char must be exactly one character")
      }
      Divider(chars[0])
    }
    Some(String("kv_line")) =>
      KvLine(field_str(map, "left"), field_str(map, "right"))
    Some(String("row3")) =>
      Row3(
        field_str(map, "name"),
        field_str(map, "qty"),
        field_str(map, "price"),
      )
    Some(String("row4")) =>
      Row4(
        field_str(map, "name"),
        field_str(map, "unit_price"),
        field_str(map, "qty"),
        field_str(map, "price"),
      )
    Some(String("barcode")) =>
      Barcode(
        barcode_system_from_json(obj_field(map, "system")),
        field_str(map, "data"),
        field_int(map, "height"),
      )
    Some(String("qr_code")) =>
      QrCode(
        field_str(map, "data"),
        field_int(map, "size"),
        qr_ec_from_json(obj_field(map, "ec")),
      )
    Some(String("feed")) => Feed(field_int(map, "lines"))
    Some(String("cut")) => Cut(cut_from_json(obj_field(map, "mode")))
    Some(String("pulse_drawer")) =>
      PulseDrawer(
        drawer_pin_from_json(obj_field(map, "pin")),
        field_int(map, "on_ms"),
        field_int(map, "off_ms"),
      )
    Some(String("beep")) =>
      Beep(field_int(map, "count"), field_int(map, "duration"))
    Some(String("raster_image")) => {
      let mode = raster_mode_from_json(obj_field(map, "mode"))
      let width = field_int(map, "width")
      let height = field_int(map, "height")
      let data = hex_to_bytes(field_str(map, "data_hex"))
      let bmp = MonoBitmap::from_packed_bytes(width, height, data) catch {
        InvalidBitmap(msg) => raise InvalidReceiptJson(msg)
      }
      RasterImage(bmp, mode)
    }
    _ => raise InvalidReceiptJson("unknown operation tag")
  }
}

///|
/// Serialize a receipt document to a lossless JSON tree.
pub fn receipt_to_json(receipt : Receipt) -> Json {
  let ops : Array[Json] = []
  for op in receipt.operations() {
    ops.push(op_to_json(op))
  }
  Json::object({
    "version": Json::number(1.0),
    "paper": paper_to_json(receipt.paper_width()),
    "ops": Json::array(ops),
  })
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
  let paper = paper_from_json(obj_field(map, "paper"))
  guard obj_field(map, "ops") is Array(arr) else {
    raise InvalidReceiptJson("ops must be an array")
  }
  let ops : Array[ReceiptOp] = []
  for item in arr {
    ops.push(op_from_json(item))
  }
  { paper, ops, }
}

///|
/// Parse and decode a receipt from a JSON string.
pub fn receipt_from_json_string(raw : String) -> Receipt raise ReceiptJsonError {
  let j = @json.parse(raw) catch {
    err => raise InvalidReceiptJson(err.to_string())
  }
  receipt_from_json(j)
}
