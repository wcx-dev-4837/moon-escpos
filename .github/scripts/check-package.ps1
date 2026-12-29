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
    foreach ($path in 'moon.mod', 'moon.pkg', 'pkg.generated.mbti', 'README.md', 'LICENSE', 'AI_USE.md', 'THIRD_PARTY.md', 'CHANGELOG.md', 'docs/DESIGN.md', 'docs/VERIFICATION.md', 'docs/USER_GUIDE.md', 'docs/REFERENCE.md', 'docs/protocol-coverage.md', 'docs/competition/duplicate-check.md', 'retail/pkg.generated.mbti', 'examples/checkout/main.mbt', 'examples/checkout/moon.pkg', 'examples/gateway/main.mbt', 'examples/gateway/moon.pkg', 'examples/refund_audit/main.mbt', 'examples/refund_audit/moon.pkg') {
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
$modRaw = Get-Content -LiteralPath "$package/moon.mod" -Raw -Encoding utf8
$nameMatch = [regex]::Match($modRaw, '(?m)^name\s*=\s*"([^"]+)"')
$versionMatch = [regex]::Match($modRaw, '(?m)^version\s*=\s*"([^"]+)"')
if (!$nameMatch.Success -or !$versionMatch.Success) {
    throw 'Could not parse module name and version from moon.mod'
}
$moduleSpec = "$($nameMatch.Groups[1].Value)@$($versionMatch.Groups[1].Value)"
Set-Content -LiteralPath "$consumer/moon.mod" -Value @"
name = "example/receipt-consumer"
import {
  "$moduleSpec",
}
"@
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

///|
test "legacy refund audit, strict ledger and safe replacement" {
  let demo = @escpos.default_demo_order()
  let item = { ..demo.items[0], qty: 1, unit_price_cents: 1000, }
  let sale = { ..demo, items: [item], discount_cents: 200, }
  let planned = @retail.plan_refund_items(sale, [], [item])
  assert_eq(planned.length(), 1)
  assert_eq(planned[0].unit_price_cents, 800)
  let old : @escpos.ReturnExchangeOrder = {
    store_name: sale.store_name,
    order_no: "R01",
    original_order_no: sale.order_no,
    cashier: sale.cashier,
    returned_items: [item],
    exchange_items: [],
    payment_method: sale.payment_method,
  }
  let a : @retail.Posting = { trade: Sale(sale), member_id: "", changes: [], }
  let b : @retail.Posting = { ..a, trade: Refund(old), }
  let report = @retail.audit_refunds([b, a])
  assert_eq(report.excess.length(), 1)
  assert_eq(report.excess[0].excess_cents, 200N)
  assert_eq(old.returned_items[0].unit_price_cents, 1000)
  assert_true((Some(@retail.validate_ledger([a, b])) catch { _ => None }) is None)
  let safe = { ..b, trade: Refund({ ..old, returned_items: planned, }), }
  @retail.validate_ledger([a, safe])
  assert_true(@retail.audit_refunds([a, safe]).excess.is_empty())
}

///|
test "non-integer JSON cannot round to an integer" {
  assert_true((Some(@escpos.parse_integer_json("1e-400")) catch { _ => None }) is None)
  assert_true((Some(@escpos.parse_integer_json("10e-1")) catch { _ => None }) is Some(_))
}
'@
# Run the README example verbatim in the consumer package.
$example = [regex]::Match($readme, '(?s)```moonbit\s+(///\|\s+test "receipt bytes and sale".*?)\s*```')
if (!$example.Success) { throw 'Missing receipt and sale example in README' }
Set-Content -LiteralPath "$consumer/quickstart_test.mbt" -Value $example.Groups[1].Value
# Build the documented downstream workflows as separate clients using only public APIs.
foreach ($wf in 'checkout', 'gateway', 'refund_audit') {
    Copy-Item -LiteralPath "$package/examples/$wf" -Destination "$consumer/$wf" -Recurse
}
Push-Location -LiteralPath $consumer
try {
    moon check --deny-warn --target all .
    moon test --deny-warn --target all .
    $expectedResults = [ordered]@{
        checkout = 'TS-M 5 -> 3 | net 2200 cents | 2 units'
        gateway = 'gateway: full 24 events -> reprint 23 events (drawer stripped, QR & raster intact)'
        refund_audit = 'refund_audit: splits [299, 300, 300] cents == 899 net | red-ink receipt & safe CSV verified'
    }
    foreach ($target in 'wasm', 'wasm-gc', 'js', 'native') {
        foreach ($wf in $expectedResults.Keys) {
            $output = moon run $wf --target $target --deny-warn
            if (($output -join "`n").Trim() -cne $expectedResults[$wf]) {
                throw "Unexpected $wf result on ${target}: $output"
            }
        }
        Write-Host "Verified 3 external workflows on $target"
    }
} finally {
    Pop-Location
}
