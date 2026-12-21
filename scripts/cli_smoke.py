"""Public CLI contract and multi-format workflow checks using only Python stdlib."""
from pathlib import Path
import json
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PROGRAM = ROOT / '_build/js/debug/build/cmd/main/main.js'


def find_node() -> str:
    node = shutil.which('node')
    if node:
        return node
    fallback = Path(r'C:\Users\Lenovo\AppData\Local\Programs\kimi-desktop\resources\resources\runtime\node.exe')
    if fallback.is_file():
        return str(fallback)
    raise RuntimeError('node executable not found on PATH')


NODE = find_node()


def run_cli(args: list[str], expect_ok: bool = True) -> subprocess.CompletedProcess[str]:
    proc = subprocess.run(
        [NODE, str(PROGRAM), *args],
        cwd=ROOT,
        capture_output=True,
        text=True,
        encoding='utf-8',
        timeout=30,
    )
    if expect_ok:
        assert proc.returncode == 0, (args, proc.returncode, proc.stdout, proc.stderr)
    else:
        assert proc.returncode == 2, (args, proc.returncode, proc.stdout, proc.stderr)
        assert 'error:' in proc.stderr, (args, proc.stderr)
    return proc


def main() -> None:
    if '--no-build' not in sys.argv:
        subprocess.run(['moon', 'build', 'cmd/main', '--target', 'js', '--deny-warn'], cwd=ROOT, check=True)

    successful = 0

    # 1. All 3 templates x 2 paper widths x 6 formats + preview parity on 58mm examples.
    for template in ('sale', 'return', 'zreport'):
        example_json = (ROOT / 'examples' / f'{template}.json').read_text(encoding='utf-8')
        expected_svg = (ROOT / 'docs/previews' / f'{template}.svg').read_text(encoding='utf-8').rstrip()
        for paper in ('58mm', '80mm'):
            for fmt in ('text', 'hex', 'disasm', 'svg', 'json', 'all'):
                out = run_cli(['--template', template, '--paper', paper, '--order-json', example_json, '--format', fmt]).stdout
                if fmt == 'svg':
                    root = ET.fromstring(out)
                    assert root.tag.endswith('svg'), (template, paper, root.tag)
                    if paper == '58mm':
                        assert out.rstrip() == expected_svg, f'preview drift for {template}'
                elif fmt == 'hex':
                    tokens = out.strip().split(' ')
                    assert tokens[:2] == ['1B', '40'], tokens[:4]
                elif fmt == 'json':
                    doc = json.loads(out)
                    assert doc['version'] == 1 and isinstance(doc['ops'], list)
                elif fmt == 'disasm':
                    assert out.startswith('INIT\n') and 'CUT ' in out
                elif fmt == 'text':
                    assert '+--' in out
                else:
                    assert '[1] Terminal Virtual Receipt Preview' in out
                successful += 1

    # 2. Exact arbitrary-precision totals beyond IEEE-754 float64 safe integer (2^53).
    huge_out = run_cli([
        '--format', 'text',
        '--item', 'Tee,L,2147483647,21474836.47',
        '--payment', '银行卡',
    ]).stdout
    assert '46116860141324206.09' in huge_out, huge_out
    successful += 1

    # 3. Peripheral toggles: logo raster, cash drawer pulse, and print beep.
    periph_hex = run_cli(['--logo', '--open-drawer', '--beep', '--payment', '微信支付', '--format', 'hex']).stdout
    assert '1D 76 30' in periph_hex and '1B 70' in periph_hex and '1B 42' in periph_hex
    no_drawer_hex = run_cli(['--payment', '微信支付', '--format', 'hex']).stdout
    assert '1B 70' not in no_drawer_hex
    successful += 2

    # 4. Bounded custom paper width succeeds inside 16..=512.
    custom_json = json.loads(run_cli(['--paper', '40', '--format', 'json']).stdout)
    assert custom_json['paper'] == {'kind': 'custom', 'columns': 40}
    successful += 1

    # 5. Rejection contracts: malformed args, out-of-budget paper, duplicate JSON keys, control-char injection.
    sale_raw = (ROOT / 'examples/sale.json').read_text(encoding='utf-8')
    dup_key_json = sale_raw.replace('"discount_cents":', '"discount_cents": 0, "discount_cents":', 1)
    bad_shift_json = json.dumps({
        'store_name': '一店',
        'cashier': '01',
        'shift_start': '2026-12-10 09:00',
        'shift_end': '2026-12-10 12:00',
        'sales': [{
            'time': '2026-12-10 12:01',
            'payment_method': '现金',
            'items': [{'sku': 'A', 'name': 'T恤', 'spec': 'M', 'qty': 1, 'unit_price_cents': 1000}],
            'discount_cents': 0,
        }],
        'returns': [],
    }, ensure_ascii=False)

    failures = [
        ['--unknown-flag'],
        ['--format', 'pdf'],
        ['--template', 'invoice'],
        ['--paper', '0'],
        ['--paper', '15'],
        ['--paper', '513'],
        ['--paper', '99999999'],
        ['--discount', '-0.01'],
        ['--item', 'T恤,白/M,1,10.00', '--discount', '10.01'],
        ['--item', 'T恤,白/M,0,10.00'],
        ['--item', 'T恤,白/M,1,-1.00'],
        ['--barcode', '12345'],
        ['--store', '注入门店\x1bp0\x10\x10'],
        ['--item', '注入商品\x1dV1,黑/L,1,99.00'],
        ['--order-json', dup_key_json],
        ['--template', 'zreport', '--order-json', bad_shift_json],
    ]
    for bad_args in failures:
        run_cli(bad_args, expect_ok=False)

    print(json.dumps({
        'status': 'pass',
        'successful_operations': successful,
        'rejected_requests': len(failures),
    }))


if __name__ == '__main__':
    main()
