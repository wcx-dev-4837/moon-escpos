///|
/// Render the receipt as a framed terminal text preview. Every non-empty
/// output line has an exact display width of `receipt.columns() + 4`.
pub fn render_text(receipt : Receipt) -> String {
  let cols = receipt.columns()
  let sb = StringBuilder()
  let border = "+" + repeat_char('-', cols + 2) + "+\n"
  sb.write_string(border)
  let mut align : Align = Left
  let mut scale_w = 1
  let frame_line = (s : String, line_align : Align) => {
    sb.write_string("| " + pad_text(s, cols, line_align) + " |\n")
  }
  let mut ends_with_cut = false
  for op in receipt.operations() {
    match op {
      Init | SetBold(_) | SetUnderline(_) | SetInvert(_) => ()
      PulseDrawer(pin, on_ms, off_ms) => {
        for
          line in wrap_by_width(
            "[CASH DRAWER: \{pin} \{on_ms}ms/\{off_ms}ms]",
            cols,
          ) {
          frame_line(line, Center)
        }
        ends_with_cut = false
      }
      Beep(count, dur) => {
        for line in wrap_by_width("[BEEP: \{count}x (unit \{dur})]", cols) {
          frame_line(line, Center)
        }
        ends_with_cut = false
      }
      RasterImage(bmp, _) => {
        let out_cols = if bmp.width > cols { cols } else { bmp.width }
        let mut y = 0
        while y < bmp.height {
          let row = StringBuilder()
          for col in 0..<out_cols {
            let x = col * bmp.width / out_cols
            let top = bmp.get_pixel(x, y)
            let bottom = bmp.get_pixel(x, y + 1)
            row.write_char(
              if top && bottom {
                '█'
              } else if top {
                '▀'
              } else if bottom {
                '▄'
              } else {
                ' '
              },
            )
          }
          frame_line(row.to_string(), align)
          y += 2
        }
        ends_with_cut = false
      }
      SetAlign(a) => {
        align = a
        ends_with_cut = false
      }
      SetScale(w, _) => {
        scale_w = clamp_int(w, 1, 8)
        ends_with_cut = false
      }
      ResetStyle => {
        align = Left
        scale_w = 1
        ends_with_cut = false
      }
      TextLine(s) => {
        let max_cols = if cols / scale_w < 1 { 1 } else { cols / scale_w }
        for line in wrap_by_width(s, max_cols) {
          frame_line(line, align)
        }
        ends_with_cut = false
      }
      Divider(ch) => {
        let cw = char_display_width(ch)
        let n = cols / (if cw < 1 { 1 } else { cw })
        frame_line(repeat_char(ch, n), Left)
        ends_with_cut = false
      }
      KvLine(l, r) => {
        for line in format_kv_line(l, r, cols) {
          frame_line(line, Left)
        }
        ends_with_cut = false
      }
      Row3(n, q, p) => {
        for line in format_row3(n, q, p, cols) {
          frame_line(line, Left)
        }
        ends_with_cut = false
      }
      Barcode(sys, data, _) => {
        frame_line("|| ||| | |||| | || |||", Center)
        for line in wrap_by_width("[BARCODE \{sys}: \{data}]", cols) {
          frame_line(line, Center)
        }
        ends_with_cut = false
      }
      QrCode(data, _, ec) => {
        for line in wrap_by_width("[QR (\{ec}): \{data}]", cols) {
          frame_line(line, Center)
        }
        ends_with_cut = false
      }
      Feed(n) => {
        for _ in 0..<n {
          frame_line("", Left)
        }
        ends_with_cut = false
      }
      Cut(mode) => {
        match mode {
          Partial => {
            let inner = StringBuilder()
            for i in 0..<(cols + 2) {
              inner.write_char(if i % 2 == 0 { '-' } else { ' ' })
            }
            sb.write_string("+" + inner.to_string() + "+\n")
          }
          Full => sb.write_string("+" + repeat_char('=', cols + 2) + "+\n")
        }
        ends_with_cut = true
      }
    }
  }
  if !ends_with_cut {
    sb.write_string(border)
  }
  sb.to_string()
}

///|
/// Method form of the terminal text preview renderer.
pub fn Receipt::render_text(self : Receipt) -> String {
  render_text(self)
}
