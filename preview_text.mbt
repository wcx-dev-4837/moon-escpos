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
      SetBold(_) | SetUnderline(_) | SetInvert(_) => ()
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
      RasterImage(bmp, mode) => {
        let (mw, mh) = mode.multipliers()
        let out_cols = (bmp.width * mw).min(cols)
        let mut y = 0
        while y < bmp.height * mh {
          let row = StringBuilder()
          for col in 0..<out_cols {
            let x = (col.to_int64() * bmp.width.to_int64() / out_cols.to_int64()).to_int()
            let top = bmp.get_pixel(x, y / mh)
            let bottom = bmp.get_pixel(x, (y + 1) / mh)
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
      Init | ResetStyle => {
        align = Left
        scale_w = 1
        ends_with_cut = false
      }
      TextLine(_)
      | Divider(_)
      | KvLine(_, _)
      | Row3(_, _, _)
      | Row4(_, _, _, _) => {
        for line in op.layout_lines(cols / scale_w) {
          frame_line(line, align)
        }
        ends_with_cut = false
      }
      Barcode(sys, data, _) => {
        let bars = "|| ||| | |||| | || |||"
        frame_line(bars[:cols.min(bars.length())].to_owned(), Center)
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
        for _ in 0..<clamp_int(n, 0, 255) {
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
