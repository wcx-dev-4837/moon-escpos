///|
/// Downstream print-gateway workflow using only public `@escpos` interfaces:
/// halftone a PGM store badge, compile checked ESC/POS bytes, audit wire events,
/// and strip cash-drawer kickout opcodes for safe customer reprints.
fn gateway_pipeline() -> String raise {
  let pgm =
    #|P2
    #|# 4x4 grayscale emblem
    #|4 4 255
    #|0   64  192 255
    #|32  96  160 224
    #|224 160 96  32
    #|255 192 64  0
  let badge = @escpos.MonoBitmap::from_pgm(pgm, mode=Atkinson)
  let receipt = @escpos.ReceiptBuilder::new(Mm58)
    .center()
    .raster_image(badge, mode=DoubleWidth)
    .bold(true)
    .text_line("月光服饰打印网关")
    .reset_style()
    .divider('-')
    .row3("加绒卫衣 (黑/XL)", "x1", "299.00")
    .kv_line("实付 (现金)", "RMB 299.00")
    .center()
    .barcode(Ean8, "9638507", height=48)
    .qrcode("https://example.com/r/POS-GW-01", module_size=4, ec=M)
    .feed(2)
    .cut(Partial)
    .pulse_drawer(pin=Pin2, on_ms=100, off_ms=200)
    .build()

  let full_bytes = receipt.encode_escpos_checked()
  let full_events = @escpos.inspect_escpos(full_bytes)
  for ev in full_events {
    if ev is EvUnknown(_) {
      fail("unexpected unknown ESC/POS frame in gateway output")
    }
  }
  let has_drawer = (ev : @escpos.DecodedEvent) => ev is EvPulseDrawer(_, _, _)
  if !full_events.any(has_drawer) {
    fail("cash sale must emit drawer pulse")
  }

  // Reprints strip PulseDrawer at the IR level so QR/text payloads stay intact.
  let reprint_ops = receipt
    .operations()
    .iter()
    .filter(op => !(op is PulseDrawer(_, _, _)))
    .collect()
  let reprint : @escpos.Receipt = {
    paper: receipt.paper_width(),
    ops: reprint_ops,
  }
  let reprint_bytes = reprint.encode_escpos_checked()
  let reprint_events = @escpos.inspect_escpos(reprint_bytes)
  if reprint_events.any(has_drawer) {
    fail("reprint stream still contains cash drawer pulse")
  }
  if !reprint.render_svg().contains("class=\"qr-module\"") {
    fail("reprint SVG missing scannable QR matrix")
  }
  "gateway: full \{full_events.length()} events -> reprint \{reprint_events.length()} events (drawer stripped, QR & raster intact)"
}

///|
fn main {
  println(gateway_pipeline() catch { err => abort(err.to_string()) })
}
