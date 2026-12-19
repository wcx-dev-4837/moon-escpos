///|
/// Model 2 block parameters by version (ISO/IEC 18004).
/// Total codewords, then (block count, parity length) for L, M, Q, H.
let qr_blocks : Array[Array[Int32]] = [
  [26, 1, 7, 1, 10, 1, 13, 1, 17],
  [44, 1, 10, 1, 16, 1, 22, 1, 28],
  [70, 1, 15, 1, 26, 2, 18, 2, 22],
  [100, 1, 20, 2, 18, 2, 26, 4, 16],
  [134, 1, 26, 2, 24, 4, 18, 4, 22],
  [172, 2, 18, 4, 16, 4, 24, 4, 28],
  [196, 2, 20, 4, 18, 6, 18, 5, 26],
  [242, 2, 24, 4, 22, 6, 22, 6, 26],
  [292, 2, 30, 5, 22, 8, 20, 8, 24],
  [346, 4, 18, 5, 26, 8, 24, 8, 28],
  [404, 4, 20, 5, 30, 8, 28, 11, 24],
  [466, 4, 24, 8, 22, 10, 26, 11, 28],
  [532, 4, 26, 9, 22, 12, 24, 16, 22],
  [581, 4, 30, 9, 24, 16, 20, 16, 24],
  [655, 6, 22, 10, 24, 12, 30, 18, 24],
  [733, 6, 24, 10, 28, 17, 24, 16, 30],
  [815, 6, 28, 11, 28, 16, 28, 19, 28],
  [901, 6, 30, 13, 26, 18, 28, 21, 28],
  [991, 7, 28, 14, 26, 21, 26, 25, 26],
  [1085, 8, 28, 16, 26, 20, 30, 25, 28],
  [1156, 8, 28, 17, 26, 23, 28, 25, 30],
  [1258, 9, 28, 17, 28, 23, 30, 34, 24],
  [1364, 9, 30, 18, 28, 25, 30, 30, 30],
  [1474, 10, 30, 20, 28, 27, 30, 32, 30],
  [1588, 12, 26, 21, 28, 29, 30, 35, 30],
  [1706, 12, 28, 23, 28, 34, 28, 37, 30],
  [1828, 12, 30, 25, 28, 34, 30, 40, 30],
  [1921, 13, 30, 26, 28, 35, 30, 42, 30],
  [2051, 14, 30, 28, 28, 38, 30, 45, 30],
  [2185, 15, 30, 29, 28, 40, 30, 48, 30],
  [2323, 16, 30, 31, 28, 43, 30, 51, 30],
  [2465, 17, 30, 33, 28, 45, 30, 54, 30],
  [2611, 18, 30, 35, 28, 48, 30, 57, 30],
  [2761, 19, 30, 37, 28, 51, 30, 60, 30],
  [2876, 19, 30, 38, 28, 53, 30, 63, 30],
  [3034, 20, 30, 40, 28, 56, 30, 66, 30],
  [3196, 21, 30, 43, 28, 59, 30, 70, 30],
  [3362, 22, 30, 45, 28, 62, 30, 74, 30],
  [3532, 24, 30, 47, 28, 65, 30, 77, 30],
  [3706, 25, 30, 49, 28, 68, 30, 81, 30],
]

///|
/// Multiply in the QR byte field with primitive polynomial x^8+x^4+x^3+x^2+1.
fn qr_mul(a : Int32, b : Int32) -> Int32 {
  let mut product = 0
  for i in 0..<8 {
    product = (product << 1) ^ (if (product & 128) != 0 { 0x11d } else { 0 })
    if (b & (128 >> i)) != 0 {
      product = product ^ a
    }
  }
  product
}

///|
/// Divide each block by the same Reed-Solomon generator, then interleave
/// data and parity separately. The longer blocks are always last.
fn qr_interleave(
  data : Array[Int32],
  blocks : Int32,
  parity : Int32,
) -> Array[Int32] {
  let generator = [1]
  let mut root = 1
  for _ in 0..<parity {
    generator.push(0)
    for k in 1..<generator.length() {
      let j = generator.length() - k
      generator[j] = generator[j] ^ qr_mul(generator[j - 1], root)
    }
    root = qr_mul(root, 2)
  }
  let short = data.length() / blocks
  let extras = data.length() % blocks
  let words = Array::make(data.length() + blocks * parity, 0)
  let mut offset = 0
  for i in 0..<blocks {
    let length = if i < blocks - extras { short } else { short + 1 }
    let rem = Array::make(parity + 1, 0)
    for j in 0..<length {
      let byte = data[offset + j]
      let index = if j < short {
        j * blocks + i
      } else {
        data.length() - blocks + i
      }
      words[index] = byte
      let lead = rem[0] ^ byte
      for k in 0..<parity {
        rem[k] = rem[k + 1] ^ qr_mul(lead, generator[k + 1])
      }
    }
    offset += length
    for j in 0..<parity {
      words[data.length() + j * blocks + i] = rem[j]
    }
  }
  words
}

///|
/// Byte segments, with ECI 26 for non-ASCII data. Use the smallest version
/// that fits the complete payload, including mode and count fields.
fn qr_payload(text : String, level : Int32) -> (Int32, Array[Int32])? {
  let bytes = encode_utf8(text)
  guard bytes.length() > 0 && bytes.length() <= 2953 else { return None }
  let eci = bytes.length() != text.length()
  for i, row in qr_blocks {
    let version = i + 1
    let count_bits = if version < 10 { 8 } else { 16 }
    let blocks = row[1 + 2 * level]
    let parity = row[2 + 2 * level]
    let capacity = row[0] - blocks * parity
    let bits = 4 + count_bits + bytes.length() * 8 + (if eci { 12 } else { 0 })
    if bits > capacity * 8 {
      continue
    }
    let data : Array[Int32] = []
    let mut pos = 0
    fn put(value : Int32, count : Int32) -> Unit {
      for k in 0..<count {
        if pos % 8 == 0 {
          data.push(0)
        }
        let bit = (value >> (count - k - 1)) & 1
        data[pos / 8] = data[pos / 8] | (bit << (7 - pos % 8))
        pos += 1
      }
    }
    if eci {
      put(7, 4)
      put(26, 8)
    }
    put(4, 4)
    put(bytes.length(), count_bits)
    for b in bytes {
      put(b.to_int(), 8)
    }
    put(0, (capacity * 8 - bits).min(4))
    let mut pad = 0xec
    while data.length() < capacity {
      data.push(pad)
      pad = pad ^ 0xfd
    }
    return Some((version, qr_interleave(data, blocks, parity)))
  }
  None
}

///|
/// Append BCH check bits to the format or version field.
fn qr_bch(value : Int32, degree : Int32, polynomial : Int32) -> Int32 {
  let mut r = value << degree
  for i in 0..<6 {
    let shift = 5 - i
    if (r & (1 << (degree + shift))) != 0 {
      r = r ^ (polynomial << shift)
    }
  }
  (value << degree) | r
}

///|
fn qr_format(grid : Array[Array[Int32]], level : Int32, mask : Int32) -> Unit {
  let n = grid.length()
  let bits = qr_bch(((level ^ 1) << 3) | mask, 10, 0x537) ^ 0x5412
  for i in 0..<15 {
    let bit = (bits >> i) & 1
    if i < 8 {
      grid[if i < 6 { i } else { i + 1 }][8] = bit
      grid[8][n - 1 - i] = bit
    } else {
      grid[8][if i == 8 { 7 } else { 14 - i }] = bit
      grid[n - 15 + i][8] = bit
    }
  }
  grid[n - 8][8] = 1
}

///|
/// A negative cell marks space available for data or remainder bits.
fn qr_patterns(version : Int32) -> Array[Array[Int32]] {
  let n = 17 + version * 4
  let grid : Array[Array[Int32]] = []
  for _ in 0..<n {
    grid.push(Array::make(n, -1))
  }
  for i in 0..<n {
    grid[i][6] = 1 - i % 2
    grid[6][i] = 1 - i % 2
  }
  for (cx, cy) in [(3, 3), (n - 4, 3), (3, n - 4)] {
    for y in (cy - 4).max(0)..<(cy + 5).min(n) {
      for x in (cx - 4).max(0)..<(cx + 5).min(n) {
        let r = (x - cx).abs().max((y - cy).abs())
        grid[y][x] = if r == 4 || r == 2 { 0 } else { 1 }
      }
    }
  }
  if version >= 2 {
    let count = version / 7 + 2
    // Even spacing measured from the last center. Version 32 is exceptional.
    let step = if version == 32 {
      26
    } else {
      (n - 13 + count - 2) / (count - 1) + 1
    }
    let centers = [6]
    for i in 1..<count {
      centers.push(n - 7 - (count - 1 - i) * (step / 2 * 2))
    }
    for cx in centers {
      for cy in centers {
        if (cx == 6 && (cy == 6 || cy == n - 7)) || (cy == 6 && cx == n - 7) {
          continue
        }
        for y in (cy - 2)..<(cy + 3) {
          for x in (cx - 2)..<(cx + 3) {
            grid[y][x] = if (x - cx).abs().max((y - cy).abs()) == 1 {
              0
            } else {
              1
            }
          }
        }
      }
    }
  }
  if version >= 7 {
    let bits = qr_bch(version, 12, 0x1f25)
    for i in 0..<18 {
      let x = n - 11 + i % 3
      grid[x][i / 3] = (bits >> i) & 1
      grid[i / 3][x] = grid[x][i / 3]
    }
  }
  qr_format(grid, 0, 0)
  grid
}

///|
fn qr_mask(id : Int32, x : Int32, y : Int32) -> Bool {
  match id {
    0 => (x + y) % 2 == 0
    1 => y % 2 == 0
    2 => x % 3 == 0
    3 => (x + y) % 3 == 0
    4 => (y / 2 + x / 3) % 2 == 0
    5 => x * y % 6 == 0
    6 => (x * y % 2 + x * y % 3) % 2 == 0
    _ => ((x + y) % 2 + x * y % 3) % 2 == 0
  }
}

///|
/// Penalize long runs, false finder patterns, 2x2 blocks and unbalanced ink.
fn qr_penalty(grid : Array[Array[Int32]]) -> Int32 {
  let n = grid.length()
  let mut penalty = 0
  let mut ink = 0
  for i in 0..<n {
    for vertical in [false, true] {
      let mut run = 0
      let mut prev = -1
      let mut bits = 0
      for j in 0..<n {
        let cell = if vertical { grid[j][i] } else { grid[i][j] }
        run = if prev == cell { run + 1 } else { 1 }
        prev = cell
        if run == 5 {
          penalty += 3
        } else if run > 5 {
          penalty += 1
        }
        bits = ((bits << 1) | cell) & 2047
        if j >= 10 && (bits == 0x05d || bits == 0x5d0) {
          penalty += 40
        }
        if !vertical {
          ink += cell
          if i > 0 &&
            j > 0 &&
            run >= 2 &&
            grid[i - 1][j] == cell &&
            grid[i - 1][j - 1] == cell {
            penalty += 3
          }
        }
      }
    }
  }
  penalty + (ink * 20 - 10 * n * n).abs() / (n * n) * 10
}

///|
fn qr_matrix(text : String, ec : QrEcLevel) -> Array[Array[Int32]]? {
  let level = match ec {
    L => 0
    M => 1
    Q => 2
    H => 3
  }
  guard qr_payload(text, level) is Some((version, words)) else { return None }
  let base = qr_patterns(version)
  let n = base.length()
  let mut best = base
  let mut lowest = 2147483647
  for mask in 0..<8 {
    let grid = base.map(row => row.copy())
    qr_format(grid, level, mask)
    let mut pos = 0
    // Traverse pairs of columns from the bottom-right, skipping the timing column.
    for stripe in 0..<(n / 2) {
      let right = n - 1 - 2 * stripe
      let right = if right <= 6 { right - 1 } else { right }
      for k in 0..<n {
        let y = if stripe % 2 == 0 { n - k - 1 } else { k }
        for d in 0..<2 {
          let x = right - d
          if grid[y][x] >= 0 {
            continue
          }
          let bit = if pos / 8 < words.length() {
            (words[pos / 8] >> (7 - pos % 8)) & 1
          } else {
            0
          }
          grid[y][x] = if qr_mask(mask, x, y) { 1 - bit } else { bit }
          pos += 1
        }
      }
    }
    let score = qr_penalty(grid)
    if score < lowest {
      lowest = score
      best = grid
    }
  }
  Some(best)
}
