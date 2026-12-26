///|
/// Match JavaScript String.trim on every backend. Include the BOM but not
/// U+0085. Only lookup keys change, never the original receipt text.
pub fn trim(value : String) -> String {
  value
  .trim(
    chars="\t\n\u000B\u000C\r \u00A0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF",
  )
  .to_owned()
}

///|
pub fn blank(value : String) -> Bool {
  trim(value).is_empty()
}
