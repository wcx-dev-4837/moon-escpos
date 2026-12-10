///|
fn main {
  let raw_args = @env.args()
  let user_args = if raw_args.length() > 1 { raw_args[1:] } else { [][:] }
  println(@escpos.run_cli_args(user_args))
}
