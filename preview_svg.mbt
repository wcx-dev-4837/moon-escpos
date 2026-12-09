///|
/// Escape the five XML special characters for safe embedding in SVG markup.
pub fn xml_escape(s : String) -> String {
  let sb = StringBuilder::new()
  for c in s {
    match c {
      '&' => sb.write_string("&amp;")
      '<' => sb.write_string("&lt;")
      '>' => sb.write_string("&gt;")
      '"' => sb.write_string("&quot;")
      '\'' => sb.write_string("&apos;")
      _ => sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// Deterministic pseudo-random bit derived from payload and module position.
fn qr_module_on(data : String, r : Int, c : Int, ec : QrEcLevel) -> Bool {
  let mut h = match ec {
    L => 17
    M => 29
    Q => 43
    H => 61
  }
  for ch in data {
    h = (h * 31 + ch.to_int()) % 1000003
  }
  ((h + r * 131 + c * 197 + r * c * 7) % 100) < 48
}

///|
/// Finder-pattern occupancy: Some(dark) inside a 7x7 finder, None elsewhere.
fn qr_finder_dark(r : Int, c : Int, n : Int) -> Bool? {
  let origins : Array[(Int, Int)] = [(0, 0), (0, n - 7), (n - 7, 0)]
  for origin in origins {
    let (oy, ox) = origin
    if r >= oy && r < oy + 7 && c >= ox && c < ox + 7 {
      let dr = r - oy
      let dc = c - ox
      let ring = if dr == 0 || dr == 6 || dc == 0 || dc == 6 {
        true
      } else {
        dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4
      }
      return Some(ring)
    }
  }
  None
}

///|
/// Render the receipt as a standalone SVG thermal-paper graphic.
pub fn render_svg(receipt : Receipt) -> String {
  let cols = receipt.columns()
  let char_w = 8
  let line_h = 22
  let margin = 16
  let inner_w = cols * char_w
  let paper_w = inner_w + margin * 2
  let body = StringBuilder::new()
  let mut y = margin + line_h
  let mut align : Align = Left
  let mut scale_w = 1
  let mut scale_h = 1
  let mut bold = false
  let mut underline : UnderlineMode = NoUnderline
  let mut invert = false
  let emit_text = (s : String) => {
    let font_size = 14 * scale_h
    let w = display_width(s) * char_w * scale_w
    let x = match align {
      Left => margin
      Right => margin + inner_w - w
      Center => margin + (inner_w - w) / 2
    }
    if invert {
      body.write_string(
        "<rect x=\"\{margin}\" y=\"\{y - font_size}\" width=\"\{inner_w}\" height=\"\{line_h * scale_h}\" fill=\"#1A1A1A\"/>\n",
      )
    }
    let fill = if invert { "#FFFFFF" } else { "#1A1A1A" }
    body.write_string(
      "<text xml:space=\"preserve\" x=\"\{x}\" y=\"\{y}\" font-family=\"monospace\" font-size=\"\{font_size}\"",
    )
    if bold {
      body.write_string(" font-weight=\"bold\"")
    }
    if underline != NoUnderline {
      body.write_string(" text-decoration=\"underline\"")
    }
    body.write_string(" fill=\"\{fill}\">")
    body.write_string(xml_escape(s))
    body.write_string("</text>\n")
    y += line_h * scale_h
  }
  let emit_centered = (text : String) => {
    let saved_align = align
    align = Center
    for line in wrap_by_width(text, cols) {
      emit_text(line)
    }
    align = saved_align
  }
  for op in receipt.operations() {
    match op {
      Init => ()
      SetAlign(a) => align = a
      SetBold(on) => bold = on
      SetUnderline(mode) => underline = mode
      SetInvert(on) => invert = on
      SetScale(w, h) => {
        scale_w = clamp_int(w, 1, 8)
        scale_h = clamp_int(h, 1, 8)
      }
      ResetStyle => {
        align = Left
        scale_w = 1
        scale_h = 1
        bold = false
        underline = NoUnderline
        invert = false
      }
      TextLine(s) => {
        let max_cols = if cols / scale_w < 1 { 1 } else { cols / scale_w }
        for line in wrap_by_width(s, max_cols) {
          emit_text(line)
        }
      }
      Divider(ch) => {
        let cw = char_display_width(ch)
        let n = cols / (if cw < 1 { 1 } else { cw })
        let saved_align = align
        align = Left
        emit_text(repeat_char(ch, n))
        align = saved_align
      }
      KvLine(l, r) => {
        let saved_align = align
        align = Left
        for line in format_kv_line(l, r, cols) {
          emit_text(line)
        }
        align = saved_align
      }
      Row3(n, q, p) => {
        let saved_align = align
        align = Left
        for line in format_row3(n, q, p, cols) {
          emit_text(line)
        }
        align = saved_align
      }
      Barcode(sys, data, h) => {
        let bar_h = clamp_int(h, 1, 255)
        let mut seed = match sys {
          Ean13 => 11
          Code128 => 23
          Code39 => 37
        }
        for ch in data {
          seed = (seed * 31 + ch.to_int()) % 1000003
        }
        let bar_count = 30
        let unit = inner_w / (bar_count * 3)
        let unit_w = if unit < 1 { 1 } else { unit }
        let total_w = bar_count * 3 * unit_w
        let mut bx = margin + (inner_w - total_w) / 2
        let by = y - line_h + 4
        for i in 0..<bar_count {
          let bw = if (seed + i * 7) % 3 != 0 { unit_w * 2 } else { unit_w }
          body.write_string(
            "<rect class=\"barcode-bar\" x=\"\{bx}\" y=\"\{by}\" width=\"\{bw}\" height=\"\{bar_h}\" fill=\"#1A1A1A\"/>\n",
          )
          bx += unit_w * 3
        }
        y += bar_h + 8
        emit_centered("[BARCODE \{sys}: \{data}]")
      }
      QrCode(data, size, ec) => {
        let module_px = clamp_int(size, 1, 8) * 2
        let n = 21
        let grid_w = n * module_px
        let gx = margin + (inner_w - grid_w) / 2
        let gy = y - line_h + 4
        for r in 0..<n {
          for c in 0..<n {
            let dark = match qr_finder_dark(r, c, n) {
              Some(v) => v
              None => qr_module_on(data, r, c, ec)
            }
            if dark {
              body.write_string(
                "<rect class=\"qr-module\" x=\"\{gx + c * module_px}\" y=\"\{gy + r * module_px}\" width=\"\{module_px}\" height=\"\{module_px}\" fill=\"#1A1A1A\"/>\n",
              )
            }
          }
        }
        y += grid_w + 8
        emit_centered("[QR (\{ec}): \{data}]")
      }
      Feed(n) => y += line_h * n
      Cut(_) => {
        body.write_string(
          "<line class=\"cut-line\" x1=\"\{margin - 8}\" y1=\"\{y}\" x2=\"\{margin + inner_w + 8}\" y2=\"\{y}\" stroke=\"#8A877E\" stroke-width=\"2\" stroke-dasharray=\"6,4\"/>\n",
        )
        y += line_h
      }
    }
  }
  let paper_h = y + margin
  let header = StringBuilder::new()
  header.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{paper_w}\" height=\"\{paper_h}\" viewBox=\"0 0 \{paper_w} \{paper_h}\">\n",
  )
  header.write_string(
    "<rect x=\"1\" y=\"1\" width=\"\{paper_w - 2}\" height=\"\{paper_h - 2}\" fill=\"#FAF9F5\" stroke=\"#D8D5CC\" stroke-width=\"2\"/>\n",
  )
  header.write_string(body.to_string())
  header.write_string("</svg>")
  header.to_string()
}

///|
/// Method form of the SVG preview renderer.
pub fn Receipt::render_svg(self : Receipt) -> String {
  render_svg(self)
}