///|
test "paper width column presets" {
  inspect(PaperWidth::Mm58.columns(), content="32")
  inspect(PaperWidth::Mm80.columns(), content="48")
  inspect(PaperWidth::Custom(42).columns(), content="42")
}

///|
test "escpos init sequence bytes" {
  let bytes = encode_init_sequence()
  inspect(bytes.length(), content="2")
  inspect(bytes[0].to_int(), content="27")
  inspect(bytes[1].to_int(), content="64")
}
