///|
let ean13_l_codes : FixedArray[String] = [
  "0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011",
  "0110111", "0001011",
]

///|
let ean13_parities : FixedArray[String] = [
  "LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG",
  "LGLGGL", "LGGLGL",
]

///|
fn push_bits(out : Array[Bool], bits : String) -> Unit {
  for c in bits {
    out.push(c == '1')
  }
}

///|
fn encode_ean13_modules(data : String) -> Array[Bool]? {
  guard data.length() == 12 || data.length() == 13 else { return None }
  let digits : Array[Int32] = []
  for c in data {
    guard c >= '0' && c <= '9' else { return None }
    digits.push(c.to_int() - '0'.to_int())
  }
  if digits.length() == 12 {
    let mut sum = 0
    for i in 0..<12 {
      sum += digits[i] * (if i % 2 == 0 { 1 } else { 3 })
    }
    digits.push((10 - sum % 10) % 10)
  }
  let out : Array[Bool] = []
  push_bits(out, "101")
  let parity = ean13_parities[digits[0]].to_array()
  for i in 0..<6 {
    let l_bits = ean13_l_codes[digits[i + 1]].to_array()
    if parity[i] == 'L' {
      for b in l_bits {
        out.push(b == '1')
      }
    } else {
      // G-code is the reversed bitwise complement of L-code.
      for j in 0..<7 {
        out.push(l_bits[6 - j] == '0')
      }
    }
  }
  push_bits(out, "01010")
  for i in 7..<13 {
    // R-code is the bitwise complement of L-code.
    for b in ean13_l_codes[digits[i]] {
      out.push(b == '0')
    }
  }
  push_bits(out, "101")
  Some(out)
}

///|
fn code39_pattern(c : Char) -> String? {
  match c {
    '0' => Some("000110100")
    '1' => Some("100100001")
    '2' => Some("001100001")
    '3' => Some("101100000")
    '4' => Some("000110001")
    '5' => Some("100110000")
    '6' => Some("001110000")
    '7' => Some("000100101")
    '8' => Some("100100100")
    '9' => Some("001100100")
    'A' => Some("100001001")
    'B' => Some("001001001")
    'C' => Some("101001000")
    'D' => Some("000011001")
    'E' => Some("100011000")
    'F' => Some("001011000")
    'G' => Some("000001101")
    'H' => Some("100001100")
    'I' => Some("001001100")
    'J' => Some("000011100")
    'K' => Some("100000011")
    'L' => Some("001000011")
    'M' => Some("101000010")
    'N' => Some("000010011")
    'O' => Some("100010010")
    'P' => Some("001010010")
    'Q' => Some("000000111")
    'R' => Some("100000110")
    'S' => Some("001000110")
    'T' => Some("000010110")
    'U' => Some("110000001")
    'V' => Some("011000001")
    'W' => Some("111000000")
    'X' => Some("010010001")
    'Y' => Some("110010000")
    'Z' => Some("011010000")
    '-' => Some("010000101")
    '.' => Some("110000100")
    ' ' => Some("011000100")
    '$' => Some("010101000")
    '/' => Some("010100010")
    '+' => Some("010001010")
    '%' => Some("000101010")
    '*' => Some("010010100")
    _ => None
  }
}

///|
fn encode_code39_modules(data : String) -> Array[Bool]? {
  guard !data.is_empty() else { return None }
  let raw = data.to_array()
  let chars : Array[Char] = ['*']
  let (start, end_) = if raw.length() >= 2 &&
    raw[0] == '*' &&
    raw[raw.length() - 1] == '*' {
    (1, raw.length() - 1)
  } else {
    (0, raw.length())
  }
  guard start < end_ else { return None }
  for i in start..<end_ {
    guard raw[i] != '*' else { return None }
    chars.push(raw[i])
  }
  chars.push('*')
  let out : Array[Bool] = []
  for idx, ch in chars {
    guard code39_pattern(ch) is Some(pat) else { return None }
    if idx > 0 {
      out.push(false)
    }
    for elem_idx, flag in pat {
      let dark = elem_idx % 2 == 0
      let width = if flag == '1' { 3 } else { 1 }
      for _ in 0..<width {
        out.push(dark)
      }
    }
  }
  Some(out)
}

///|
let code128_widths : FixedArray[String] = [
  "212222", "222122", "222221", "121223", "121322", "131222", "122213", "122312",
  "132212", "221213", "221312", "231212", "112232", "122132", "122231", "113222",
  "123122", "123221", "223211", "221132", "221231", "213212", "223112", "312131",
  "311222", "321122", "321221", "312212", "322112", "322211", "212123", "212321",
  "232121", "111323", "131123", "131321", "112313", "132113", "132311", "211313",
  "231113", "231311", "112133", "112331", "132131", "113123", "113321", "133121",
  "313121", "211331", "231131", "213113", "213311", "213131", "311123", "311321",
  "331121", "312113", "312311", "332111", "314111", "221411", "431111", "111224",
  "111422", "121124", "121421", "141122", "141221", "112214", "112412", "122114",
  "122411", "142112", "142211", "241211", "221114", "413111", "241112", "134111",
  "111242", "121142", "121241", "114212", "124112", "124211", "411212", "421112",
  "421211", "212141", "214121", "412121", "111143", "111341", "131141", "114113",
  "114311", "411113", "411311", "113141", "114131", "311141", "411131", "211412",
  "211214", "211232", "2331112",
]

///|
fn append_code128_symbol(out : Array[Bool], sym : Int32) -> Unit {
  for idx, ch in code128_widths[sym] {
    let dark = idx % 2 == 0
    let w = ch.to_int() - '0'.to_int()
    for _ in 0..<w {
      out.push(dark)
    }
  }
}

///|
fn encode_code128_modules(data : String) -> Array[Bool]? {
  guard !data.is_empty() else { return None }
  let symbols : Array[Int32] = []
  if data.has_prefix("{C") {
    let body = data[2:].to_owned().to_array()
    guard body.length() >= 2 && body.length() % 2 == 0 else { return None }
    symbols.push(105)
    let mut i = 0
    while i < body.length() {
      let hi = body[i]
      let lo = body[i + 1]
      guard hi >= '0' && hi <= '9' && lo >= '0' && lo <= '9' else {
        return None
      }
      symbols.push(
        (hi.to_int() - '0'.to_int()) * 10 + (lo.to_int() - '0'.to_int()),
      )
      i += 2
    }
  } else if data.has_prefix("{A") {
    let body = data[2:].to_owned().replace_all(old="{{", new="{")
    guard !body.is_empty() else { return None }
    symbols.push(103)
    for c in body {
      let cp = c.to_int()
      guard cp >= 0 && cp <= 95 else { return None }
      symbols.push(if cp < 32 { cp + 64 } else { cp - 32 })
    }
  } else {
    let body = if data.has_prefix("{B") {
      data[2:].to_owned().replace_all(old="{{", new="{")
    } else {
      data
    }
    guard !body.is_empty() else { return None }
    symbols.push(104)
    for c in body {
      let cp = c.to_int()
      guard cp >= 32 && cp <= 127 else { return None }
      symbols.push(cp - 32)
    }
  }
  let mut checksum = symbols[0]
  for i in 1..<symbols.length() {
    checksum = (checksum + i * symbols[i]) % 103
  }
  symbols.push(checksum)
  symbols.push(106)
  let out : Array[Bool] = []
  for sym in symbols {
    append_code128_symbol(out, sym)
  }
  Some(out)
}

///|
/// Encode a valid 1D barcode into exact dark/light module bits (ISO/IEC 15420,
/// 16388, 15417), or `None` when the payload violates the symbology rules.
fn barcode_modules(system : BarcodeSystem, data : String) -> Array[Bool]? {
  match system {
    Ean13 => encode_ean13_modules(data)
    Code39 => encode_code39_modules(data)
    Code128 => encode_code128_modules(data)
  }
}
