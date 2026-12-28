///|
fn beep_caption(count : Int32, duration : Int32) -> String {
  let (times, unit) = beep_parameters(count, duration)
  "[BEEP: \{times}x (unit \{unit})]"
}

///|
fn drawer_caption(pin : DrawerPin, on_ms : Int32, off_ms : Int32) -> String {
  let on = drawer_ticks(on_ms) * 2
  let off = drawer_ticks(off_ms) * 2
  "[CASH DRAWER: \{pin} \{on}ms/\{off}ms]"
}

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
  let caption = (text : String) => {
    for line in wrap_by_width(text, cols) {
      frame_line(line, Center)
    }
  }
  let mut ends_with_cut = false
  for op in receipt.operations() {
    match op {
      SetBold(_)
      | SetUnderline(_)
      | SetInvert(_)
      | SelectCodePage(_)
      | SetChineseMode(_) => continue
      PulseDrawer(pin, on_ms, off_ms) =>
        caption(drawer_caption(pin, on_ms, off_ms))
      Beep(count, dur) => caption(beep_caption(count, dur))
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
      }
      SetAlign(a) => align = a
      SetScale(w, _) => scale_w = w.clamp(min=1, max=8)
      Init | ResetStyle => {
        align = Left
        scale_w = 1
      }
      TextLine(_)
      | Divider(_)
      | KvLine(_, _)
      | Row3(_, _, _)
      | Row4(_, _, _, _) =>
        for line in op.layout_lines(cols / scale_w) {
          frame_line(line, align)
        }
      Barcode(sys, data, _) => {
        let bars = "|| ||| | |||| | || |||"
        frame_line(bars[:cols.min(bars.length())].to_owned(), Center)
        caption("[BARCODE \{sys}: \{data}]")
      }
      QrCode(data, _, ec) => caption("[QR (\{ec}): \{data}]")
      Feed(n) =>
        for _ in 0..<n.clamp(min=0, max=255) {
          frame_line("", Left)
        }
      Cut(mode) =>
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
    }
    ends_with_cut = op is Cut(_)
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
