///|
test "the built-in CLI exchange refunds one tee at the default sale's net price" {
  let sale = @escpos.default_demo_order()
  let cfg = @escpos.parse_cli_args(["--template", "return"][:])
  guard cfg.template is ReturnExchange(order) else { fail("expected a return") }
  assert_eq(order.original_order_no, sale.order_no)
  assert_eq(order.store_name, sale.store_name)
  let quote = @retail.plan_refundable_cents(sale, [], order.returned_items)
  assert_eq(quote, 6305N)
  assert_eq(order.totals().returned_cents, quote)
  assert_eq(order.totals().difference_cents, -315N)
}
