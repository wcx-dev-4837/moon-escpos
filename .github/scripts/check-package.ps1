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
    foreach ($path in 'moon.mod', 'moon.pkg', 'pkg.generated.mbti', 'README.md', 'LICENSE', 'docs/DESIGN.md', 'docs/VERIFICATION.md', 'retail/pkg.generated.mbti', 'examples/checkout/main.mbt', 'examples/checkout/moon.pkg') {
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
  "wcx-dev-4837/moon-escpos@0.2.0",
}
'@
# Validate the documented imports as well as the example that uses them.
$readme = Get-Content -LiteralPath "$package/README.md" -Raw -Encoding utf8
$imports = [regex]::Match($readme, '(?s)```moonbit\s+(import\s*\{.*?)\s*```')
if (!$imports.Success) { throw 'Missing quickstart imports in README' }
Set-Content -LiteralPath "$consumer/moon.pkg" -Value $imports.Groups[1].Value
Set-Content -LiteralPath "$consumer/receipt_test.mbt" -Value @'
///|
test "external receipt roundtrip" {
  let receipt = @escpos.ReceiptBuilder::new(Mm58).text_line("OK").build()
  let bytes = receipt.encode_escpos_checked()
  assert_eq(@escpos.bytes_to_hex(bytes), "1B 40 4F 4B 0A")
  assert_eq(@escpos.receipt_from_json_string(receipt.to_json_string()), receipt)
}
'@
# Run the README example verbatim in the consumer package.
$example = [regex]::Match($readme, '(?s)```moonbit\s+(///\|\s+test "receipt bytes and sale".*?)\s*```')
if (!$example.Success) { throw 'Missing receipt and sale example in README' }
Set-Content -LiteralPath "$consumer/quickstart_test.mbt" -Value $example.Groups[1].Value
# Build the documented checkout as a separate client using only public APIs.
Copy-Item -LiteralPath "$package/examples/checkout" -Destination "$consumer/checkout" -Recurse
Push-Location -LiteralPath $consumer
try {
    $checkout = moon run checkout --target js
    if (($checkout -join "`n").Trim() -cne 'TS-M 5 -> 3 | net 2200 cents | 2 units') {
        throw "Unexpected checkout result: $checkout"
    }
    Write-Host "Verified retail example as an external consumer"
    moon check --deny-warn --target all .
    moon test --target all .
} finally {
    Pop-Location
}
