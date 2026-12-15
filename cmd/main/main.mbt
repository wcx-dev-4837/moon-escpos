///|
// Node includes both the executable and the script in process.argv.
#cfg(target="js")
const ARG_START : Int32 = 2

///|
#cfg(not(target="js"))
const ARG_START : Int32 = 1

///|
fn main {
  let raw_args = @env.args()
  let user_args = raw_args[ARG_START.min(raw_args.length()):]
  match @escpos.run_cli_args_result(user_args) {
    Ok(output) => println(output)
    Err(message) => {
      eprintln(message)
      @env.exit(2)
    }
  }
}
