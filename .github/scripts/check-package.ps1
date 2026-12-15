# Run after moon package. Use an isolated workspace so imports cannot resolve to the checkout.
param([Parameter(Mandatory)][string] $Scratch)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Join-Path (Resolve-Path -LiteralPath $Scratch).Path ("escpos-" + [guid]::NewGuid())
$package = Join-Path $root 'library'
$consumer = Join-Path $root 'consumer'
$archives = @(Get-ChildItem -Path '_build/publish/*.zip' -File)
if ($archives.Count -ne 1) {
    throw 'Expected one release archive. Run moon clean and moon package first.'
}
Expand-Archive -LiteralPath $archives[0].FullName -DestinationPath $package
Push-Location -LiteralPath $package
try {
    foreach ($path in 'moon.mod', 'moon.pkg', 'pkg.generated.mbti', 'README.md', 'LICENSE', 'docs/DESIGN.md') {
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Archive missing $path" }
    }
    foreach ($template in 'sale', 'return', 'zreport') {
        $json = Get-Content -LiteralPath "examples/$template.json" -Raw -Encoding utf8
        $svg = moon run cmd/main -- --template $template --paper 58mm --order-json $json --format svg
        $actual = ($svg -join "`n").TrimEnd()
        $expected = (Get-Content -LiteralPath "docs/previews/$template.svg" -Encoding utf8) -join "`n"
        if ($actual -cne $expected) { throw "Regenerate docs/previews/$template.svg from examples/$template.json" }
        if (([xml]$actual).DocumentElement.LocalName -ne 'svg') { throw "Invalid $template SVG" }
        Write-Host "Verified $template preview"
    }
} finally {
    Pop-Location
}

New-Item -ItemType Directory -Path $consumer | Out-Null
Set-Content -LiteralPath "$root/moon.work" -Value 'members = ["library", "consumer"]'
Set-Content -LiteralPath "$consumer/moon.mod" -Value @'
name = "example/receipt-consumer"
import {
  "wcx-dev-4837/moon-escpos@0.1.0",
}
'@
Set-Content -LiteralPath "$consumer/moon.pkg" -Value @'
import {
  "wcx-dev-4837/moon-escpos" @escpos,
} for "test"
'@
Set-Content -LiteralPath "$consumer/receipt_test.mbt" -Value @'
///|
test "external receipt roundtrip" {
  let receipt = @escpos.ReceiptBuilder::new(Mm58).text_line("OK").build()
  let bytes = receipt.encode_escpos_checked()
  assert_eq(@escpos.bytes_to_hex(bytes), "1B 40 4F 4B 0A")
  assert_eq(@escpos.receipt_from_json_string(receipt.to_json_string()), receipt)
}
'@
Push-Location -LiteralPath $consumer
try {
    moon check --deny-warn --target all .
    moon test --target all .
} finally {
    Pop-Location
}
