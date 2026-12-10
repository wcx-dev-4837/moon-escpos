///|
/// Display column width of a single character on thermal printer fonts.
pub fn char_display_width(c : Char) -> Int32 {
  let cp = c.to_int()
  if cp < 0x20 || cp == 0x7F {
    0
  } else if cp <= 0x7E {
    1
  } else if (cp >= 0x3000 && cp <= 0x303F) ||
    (cp >= 0xFF01 && cp <= 0xFF60) ||
    (cp >= 0xFFE0 && cp <= 0xFFE6) ||
    (cp >= 0x3040 && cp <= 0x312F) ||
    (cp >= 0x3400 && cp <= 0x4DBF) ||
    (cp >= 0x4E00 && cp <= 0x9FFF) ||
    (cp >= 0xAC00 && cp <= 0xD7AF) ||
    (cp >= 0xF900 && cp <= 0xFAFF) ||
    (cp >= 0x1F300 && cp <= 0x1FAFF) {
    2
  } else {
    1
  }
}

///|
/// Total display column width of a string (CJK characters count as 2).
pub fn display_width(s : String) -> Int32 {
  let mut w = 0
  for c in s {
    w += char_display_width(c)
  }
  w
}

///|
/// Build a string by repeating a character `count` times (negative counts yield "").
pub fn repeat_char(c : Char, count : Int32) -> String {
  if count <= 0 {
    return ""
  }
  let sb = StringBuilder()
  for _ in 0..<count {
    sb.write_char(c)
  }
  sb.to_string()
}

///|
/// Pad a string with spaces to `target_cols` display columns per alignment.
pub fn pad_text(s : String, target_cols : Int32, align : Align) -> String {
  let w = display_width(s)
  if w >= target_cols {
    return s
  }
  let gap = target_cols - w
  match align {
    Left => s + repeat_char(' ', gap)
    Right => repeat_char(' ', gap) + s
    Center => {
      let left_gap = gap / 2
      repeat_char(' ', left_gap) + s + repeat_char(' ', gap - left_gap)
    }
  }
}

///|
/// Wrap text into lines no wider than `max_cols`, splitting on newlines first
/// and never breaking a 2-column CJK character across a line boundary.
pub fn wrap_by_width(text : String, max_cols : Int32) -> Array[String] {
  let cols = if max_cols < 1 { 1 } else { max_cols }
  let result : Array[String] = []
  let mut line = StringBuilder()
  let mut cur_w = 0
  for c in text {
    if c == '\n' {
      result.push(line.to_string())
      line = StringBuilder()
      cur_w = 0
      continue
    }
    let w = char_display_width(c)
    if cur_w + w > cols {
      result.push(line.to_string())
      line = StringBuilder()
      cur_w = 0
    }
    line.write_char(c)
    cur_w += w
  }
  result.push(line.to_string())
  result
}

///|
/// Format a key/value line: single line when it fits, otherwise wrap the key
/// and emit the value right-aligned on its own final line.
pub fn format_kv_line(
  left : String,
  right : String,
  total_cols : Int32,
) -> Array[String] {
  let lw = display_width(left)
  let rw = display_width(right)
  if lw + 1 + rw <= total_cols {
    [left + repeat_char(' ', total_cols - lw - rw) + right]
  } else {
    let lines = wrap_by_width(left, total_cols)
    lines.push(pad_text(right, total_cols, Right))
    lines
  }
}

///|
/// Format an apparel retail 3-column detail row (item/spec, qty, amount).
/// Long item names wrap onto continuation lines below the first row.
pub fn format_row3(
  name : String,
  qty : String,
  price : String,
  total_cols : Int32,
) -> Array[String] {
  let (qty_cols, price_cols) = if total_cols >= 48 { (6, 10) } else { (5, 8) }
  let name_cols = total_cols - qty_cols - price_cols - 2
  let name_lines = wrap_by_width(name, name_cols)
  let result : Array[String] = []
  for i, part in name_lines {
    let padded_name = pad_text(part, name_cols, Left)
    if i == 0 {
      result.push(
        padded_name +
        " " +
        pad_text(qty, qty_cols, Right) +
        " " +
        pad_text(price, price_cols, Right),
      )
    } else {
      result.push(padded_name)
    }
  }
  result
}
