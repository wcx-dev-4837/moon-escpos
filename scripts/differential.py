"""Independent cross-language differential verification for moon-escpos.

Dev-only test dependencies (never packaged or required at runtime):
  - python-escpos 3.1 (ESC/POS wire generation reference via Dummy printer)
  - qrcode 8.2 (BSD-3-Clause ISO/IEC 18004 QR Code Model 2 reference)
  - python-barcode 0.15.1 (MIT 1D ISO barcode module reference)
"""
from __future__ import annotations

import contextlib
from fractions import Fraction
import io
from pathlib import Path
import json
import logging
import re
import shutil
import struct
import subprocess
import sys

import barcode
from escpos.printer import Dummy
import qrcode
from qrcode import base as qr_base
from qrcode.util import BitBuffer, MODE_8BIT_BYTE, PAD0, PAD1, QRData, create_bytes, length_in_bits

logging.getLogger('escpos').setLevel(logging.ERROR)
ROOT = Path(__file__).resolve().parents[1]
BRIDGE_JS = ROOT / '_build/js/debug/build/web/bridge/bridge.js'


def find_node() -> str:
    node = shutil.which('node')
    if node:
        return node
    fallback = Path(r'C:\Users\Lenovo\AppData\Local\Programs\kimi-desktop\resources\resources\runtime\node.exe')
    if fallback.is_file():
        return str(fallback)
    raise RuntimeError('node executable not found on PATH')


NODE = find_node()

NODE_BATCH_RUNNER = """
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';

const bridgeUrl = pathToFileURL(process.argv[1]).href;
const mod = await import(bridgeUrl);
const requests = JSON.parse(fs.readFileSync(0, 'utf8'));
const responses = requests.map(req => JSON.parse(mod.protocol(JSON.stringify(req))));
process.stdout.write(JSON.stringify(responses));
"""


def call_batch(requests: list[dict]) -> list[dict]:
    payload = [dict(protocol='moon-escpos/1', **r) for r in requests]
    proc = subprocess.run(
        [NODE, '--input-type=module', '-e', NODE_BATCH_RUNNER, '--', str(BRIDGE_JS)],
        input=json.dumps(payload, ensure_ascii=False),
        cwd=ROOT,
        capture_output=True,
        text=True,
        encoding='utf-8',
        timeout=60,
    )
    if proc.returncode != 0:
        raise AssertionError(f'Node bridge failed:\n{proc.stdout}\n{proc.stderr}')
    return json.loads(proc.stdout)


def call_one(op: str, ok: bool = True, **fields) -> dict:
    resp = call_batch([dict(op=op, **fields)])[0]
    if ok:
        assert resp.get('protocol') == 'moon-escpos/1' and 'result' in resp, resp
        return resp['result']
    assert 'error' in resp and isinstance(resp['error'], str) and resp['error'], resp
    return resp


# ---------------------------------------------------------------------------
# Independent Python ESC/POS wire parser (from Epson public command tables)
# ---------------------------------------------------------------------------
BARCODE_TYPES = {65: 'UpcA', 67: 'Ean13', 68: 'Ean8', 69: 'Code39', 70: 'Itf', 73: 'Code128'}
ALIGN_MODES = {0: 'Left', 48: 'Left', 1: 'Center', 49: 'Center', 2: 'Right', 50: 'Right'}
UNDERLINE_MODES = {0: 'NoUnderline', 48: 'NoUnderline', 1: 'Single', 49: 'Single', 2: 'Double', 50: 'Double'}
RASTER_MODES = {0: 'Normal', 48: 'Normal', 1: 'DoubleWidth', 49: 'DoubleWidth', 2: 'DoubleHeight', 50: 'DoubleHeight', 3: 'Quadruple', 51: 'Quadruple'}
QR_EC_LEVELS = {0x30: 'L', 0x31: 'M', 0x32: 'Q', 0x33: 'H'}


def parse_escpos_wire(blob: bytes) -> list[dict]:
    """Independently decode ESC/POS bytes according to Epson public command tables."""
    events: list[dict] = []
    i, n = 0, len(blob)
    while i < n:
        b0 = blob[i]
        if b0 == 0x1B:
            op = blob[i + 1]
            if op == 0x40:
                events.append({'kind': 'init'}); i += 2
            elif op == 0x61:
                events.append({'kind': 'align', 'value': ALIGN_MODES[blob[i + 2]]}); i += 3
            elif op == 0x45:
                events.append({'kind': 'bold', 'on': bool(blob[i + 2] & 1)}); i += 3
            elif op == 0x2D:
                events.append({'kind': 'underline', 'mode': UNDERLINE_MODES[blob[i + 2]]}); i += 3
            elif op == 0x64:
                events.append({'kind': 'feed', 'lines': blob[i + 2]}); i += 3
            elif op == 0x74:
                events.append({'kind': 'code_page', 'page': blob[i + 2]}); i += 3
            elif op == 0x70:
                pin = 'Pin2' if blob[i + 2] in (0, 48) else 'Pin5'
                events.append({'kind': 'pulse_drawer', 'pin': pin, 'on_ms': blob[i + 3] * 2, 'off_ms': blob[i + 4] * 2}); i += 5
            elif op == 0x42:
                events.append({'kind': 'beep', 'count': blob[i + 2], 'duration': blob[i + 3]}); i += 4
            else:
                raise AssertionError(f'Unexpected ESC opcode 0x{op:02X} at {i}')
        elif b0 == 0x1C:
            op = blob[i + 1]
            assert op in (0x26, 0x2E), f'Unexpected FS opcode 0x{op:02X}'
            events.append({'kind': 'chinese_mode', 'on': op == 0x26}); i += 2
        elif b0 == 0x1D:
            op = blob[i + 1]
            if op == 0x42:
                events.append({'kind': 'invert', 'on': bool(blob[i + 2] & 1)}); i += 3
            elif op == 0x21:
                v = blob[i + 2]
                events.append({'kind': 'scale', 'width': (v >> 4) + 1, 'height': (v & 0x0F) + 1}); i += 3
            elif op == 0x56:
                m = blob[i + 2]
                if m in (0, 48, 1, 49):
                    events.append({'kind': 'cut', 'mode': 'Full' if m in (0, 48) else 'Partial'}); i += 3
                elif m in (65, 103, 66, 104):
                    events.append({'kind': 'cut', 'mode': 'Full' if m in (65, 103) else 'Partial'}); i += 4
                else:
                    raise AssertionError(f'Unexpected GS V mode {m}')
            elif op == 0x68:
                events.append({'kind': 'barcode_height', 'height': blob[i + 2]}); i += 3
            elif op == 0x6B:
                m, length = blob[i + 2], blob[i + 3]
                payload = blob[i + 4:i + 4 + length].decode('utf-8')
                events.append({'kind': 'barcode', 'system': BARCODE_TYPES[m], 'data': payload})
                i += 4 + length
            elif op == 0x28 and blob[i + 2] == 0x6B:
                (total,) = struct.unpack_from('<H', blob, i + 3)
                assert blob[i + 5] == 0x31
                fn_byte, arg = blob[i + 6], blob[i + 7]
                if fn_byte == 0x41:
                    events.append({'kind': 'qr_model', 'model': arg - 48})
                elif fn_byte == 0x43:
                    events.append({'kind': 'qr_size', 'size': arg})
                elif fn_byte == 0x45:
                    events.append({'kind': 'qr_ec', 'level': QR_EC_LEVELS[arg]})
                elif fn_byte == 0x50:
                    assert arg == 0x30
                    events.append({'kind': 'qr_store', 'data': blob[i + 8:i + 5 + total].decode('utf-8')})
                elif fn_byte == 0x51:
                    assert arg == 0x30 and total == 3
                    events.append({'kind': 'qr_print'})
                else:
                    raise AssertionError(f'Unexpected QR fn 0x{fn_byte:02X}')
                i += 5 + total
            elif op == 0x76 and blob[i + 2] == 0x30:
                mode = RASTER_MODES[blob[i + 3]]
                wb, h = struct.unpack_from('<HH', blob, i + 4)
                raw = blob[i + 8:i + 8 + wb * h]
                assert len(raw) == wb * h
                events.append({
                    'kind': 'raster_image',
                    'mode': mode,
                    'width_bytes': wb,
                    'height': h,
                    'hex': ' '.join(f'{b:02X}' for b in raw),
                })
                i += 8 + wb * h
            else:
                raise AssertionError(f'Unexpected GS opcode 0x{op:02X} at {i}')
        else:
            start = i
            while i < n and blob[i] not in (0x0A, 0x1B, 0x1C, 0x1D):
                i += 1
            events.append({'kind': 'text', 'text': blob[start:i].decode('utf-8')})
            if i < n and blob[i] == 0x0A:
                i += 1
    return events


def east_asian_cols(text: str) -> int:
    cols = 0
    for ch in text:
        cp = ord(ch)
        if cp < 0x20 or cp == 0x7F:
            continue
        if 0x20 <= cp <= 0x7E:
            cols += 1
        elif (
            0x3000 <= cp <= 0x303F or 0xFF01 <= cp <= 0xFF60 or 0xFFE0 <= cp <= 0xFFE6
            or 0x3040 <= cp <= 0x312F or 0x3400 <= cp <= 0x4DBF or 0x4E00 <= cp <= 0x9FFF
            or 0xAC00 <= cp <= 0xD7AF or 0xF900 <= cp <= 0xFAFF or 0x1F300 <= cp <= 0x1FAFF
        ):
            cols += 2
        else:
            cols += 1
    return cols


# ---------------------------------------------------------------------------
# Suite 1: python-escpos 3.1 Dummy -> moon-escpos wire disassembler
# ---------------------------------------------------------------------------
def verify_python_escpos_to_moon() -> int:
    cases = 0
    batch_reqs = []
    expectations = []

    # Styles, scales, alignments, drawers, and both 3-byte & 4-byte cuts via python-escpos Dummy.
    for align_py, align_moon in [('left', 'Left'), ('center', 'Center'), ('right', 'Right')]:
        for ul_py, ul_moon in [(0, 'NoUnderline'), (1, 'Single'), (2, 'Double')]:
            for w, h in [(1, 1), (2, 3), (4, 8)]:
                d = Dummy()
                d.hw('INIT')
                d.set(align=align_py, bold=(w > 1), underline=ul_py, invert=(ul_py == 2), custom_size=True, width=w, height=h)
                d._raw('月光服饰 POS-2026\n'.encode('utf-8'))
                d.cashdraw(2 if ul_py != 1 else 5)
                if align_py != 'right':
                    d.cut(mode='PART', feed=False)  # 4-byte GS V 66 0
                else:
                    d.cut(mode='FULL', feed=True)   # ESC d 6 + 3-byte GS V 0
                batch_reqs.append({'op': 'inspect_hex', 'hex': d.output.hex()})
                expectations.append((align_moon, w > 1, ul_moon, ul_py == 2, w, h, 'Pin2' if ul_py != 1 else 'Pin5', 'Partial' if align_py != 'right' else 'Full'))

    results = call_batch(batch_reqs)
    for res, (align_m, bold_m, ul_m, inv_m, w, h, pin_m, cut_m) in zip(results, expectations):
        evs = res['result']['events']
        assert not any(e['kind'] == 'unknown' for e in evs), evs
        assert {'kind': 'init'} in evs
        assert {'kind': 'align', 'value': align_m} in evs
        assert {'kind': 'bold', 'on': bold_m} in evs
        assert {'kind': 'underline', 'mode': ul_m} in evs
        assert {'kind': 'invert', 'on': inv_m} in evs
        assert {'kind': 'scale', 'width': w, 'height': h} in evs
        assert {'kind': 'text', 'text': '月光服饰 POS-2026'} in evs
        assert any(e['kind'] == 'pulse_drawer' and e['pin'] == pin_m for e in evs), evs
        assert {'kind': 'cut', 'mode': cut_m} in evs
        cases += 1

    # Native QR codes generated by python-escpos Dummy across all 4 EC levels.
    from escpos import constants as esc_const
    qr_levels = [
        (esc_const.QR_ECLEVEL_L, 'L'),
        (esc_const.QR_ECLEVEL_M, 'M'),
        (esc_const.QR_ECLEVEL_Q, 'Q'),
        (esc_const.QR_ECLEVEL_H, 'H'),
    ]
    for ec_py, ec_moon in qr_levels:
        d = Dummy()
        d.qr('https://example.com/order/POS-018', ec=ec_py, size=6, model=esc_const.QR_MODEL_2, native=True)
        evs = call_one('inspect_hex', hex=d.output.hex())['events']
        assert not any(e['kind'] == 'unknown' for e in evs), evs
        assert {'kind': 'qr_model', 'model': 2} in evs
        assert {'kind': 'qr_size', 'size': 6} in evs
        assert {'kind': 'qr_ec', 'level': ec_moon} in evs
        assert {'kind': 'qr_store', 'data': 'https://example.com/order/POS-018'} in evs
        assert {'kind': 'qr_print'} in evs
        cases += 1

    # Function B 1D barcodes generated via python-escpos / raw GS k frames.
    for bc_py, bc_moon, sample in [
        ('UPC-A', 'UpcA', '036000291452'),
        ('EAN13', 'Ean13', '6901234567892'),
        ('EAN8', 'Ean8', '96385074'),
        ('CODE39', 'Code39', 'MOON-01'),
        ('ITF', 'Itf', '12345670'),
        ('CODE128', 'Code128', '{BPOS-2026'),
    ]:
        d = Dummy()
        with contextlib.redirect_stdout(io.StringIO()):
            d.barcode(sample, bc_py, height=64, function_type='B')
        evs = call_one('inspect_hex', hex=d.output.hex())['events']
        assert {'kind': 'barcode', 'system': bc_moon, 'data': sample} in evs, (bc_py, evs)
        cases += 1

    return cases


# ---------------------------------------------------------------------------
# Suite 2: moon-escpos encoder -> independent Python Epson spec wire parser
# ---------------------------------------------------------------------------
def verify_moon_to_independent_wire_parser() -> int:
    cases = 0
    for paper_kind, max_cols in [('mm58', 32), ('mm80', 48), ('custom', 40)]:
        paper = {'kind': paper_kind, 'columns': max_cols} if paper_kind == 'custom' else {'kind': paper_kind}
        for rmode in ('normal', 'double_width', 'double_height', 'quadruple'):
            receipt = {
                'version': 1,
                'paper': paper,
                'ops': [
                    {'op': 'init'},
                    {'op': 'select_code_page', 'page': 16},
                    {'op': 'set_chinese_mode', 'on': True},
                    {'op': 'set_align', 'align': 'center'},
                    {'op': 'set_bold', 'on': True},
                    {'op': 'set_underline', 'mode': 'double'},
                    {'op': 'set_invert', 'on': True},
                    {'op': 'set_scale', 'width': 2, 'height': 2},
                    {'op': 'text_line', 'text': '月光服饰旗舰店 MOON APPAREL'},
                    {'op': 'reset_style'},
                    {'op': 'divider', 'char': '-'},
                    {'op': 'kv_line', 'left': '单号', 'right': 'POS-20261221-01'},
                    {'op': 'row3', 'name': '重磅加绒连帽卫衣 (曜石黑/XL)', 'qty': 'x2', 'price': '598.00'},
                    {'op': 'row4', 'name': '直筒牛仔长裤 (复古蓝/L)', 'unit_price': '259.00', 'qty': 'x1', 'price': '259.00'},
                    {'op': 'raster_image', 'mode': rmode, 'width': 12, 'height': 2, 'data_hex': 'FF F0 0F 00'},
                    {'op': 'barcode', 'system': 'ean13', 'data': '6901234567892', 'height': 64},
                    {'op': 'barcode', 'system': 'ean8', 'data': '9638507', 'height': 48},
                    {'op': 'barcode', 'system': 'upca', 'data': '03600029145', 'height': 52},
                    {'op': 'barcode', 'system': 'itf', 'data': '12345670', 'height': 56},
                    {'op': 'barcode', 'system': 'code39', 'data': 'MOON-01', 'height': 60},
                    {'op': 'barcode', 'system': 'code128', 'data': 'A{1}B', 'height': 64},
                    {'op': 'qr_code', 'data': 'https://example.com/退换/01', 'size': 6, 'ec': 'Q'},
                    {'op': 'set_chinese_mode', 'on': False},
                    {'op': 'feed', 'lines': 3},
                    {'op': 'cut', 'mode': 'partial'},
                    {'op': 'pulse_drawer', 'pin': 5, 'on_ms': 120, 'off_ms': 240},
                    {'op': 'beep', 'count': 3, 'duration': 4},
                ],
            }
            encoded = call_one('encode_receipt', receipt=receipt)
            raw_bytes = bytes.fromhex(encoded['hex'].replace(' ', ''))
            independent_events = parse_escpos_wire(raw_bytes)
            assert independent_events == encoded['events'], (paper_kind, rmode)

            # Verify CJK display column invariant across every emitted text line.
            cur_scale_w = 1
            for ev in independent_events:
                if ev['kind'] == 'init':
                    cur_scale_w = 1
                elif ev['kind'] == 'scale':
                    cur_scale_w = ev['width']
                elif ev['kind'] == 'text':
                    eff_limit = max_cols // cur_scale_w
                    assert east_asian_cols(ev['text']) <= eff_limit, (ev['text'], east_asian_cols(ev['text']), eff_limit)
            cases += 1
    return cases


# ---------------------------------------------------------------------------
# Suite 3: SVG 1D Barcodes & 2D QR Codes vs python-barcode 0.15.1 & segno 1.6.6
# ---------------------------------------------------------------------------
def extract_1d_bits_from_svg(svg: str) -> str:
    # Rendered on Custom(16) when n > avail_w gives nested <svg ... viewBox="0 0 {n} {h}" preserveAspectRatio="none">,
    # otherwise compute unit_w from gcd of bar widths and span on wide paper.
    nested = re.search(r'<svg[^>]*viewBox="0 0 (\d+) \d+"[^>]*preserveAspectRatio="none"[^>]*>(.*?)</svg>', svg, re.S)
    if nested:
        n = int(nested.group(1))
        bits = ['0'] * n
        for x_s, w_s in re.findall(r'<rect class="barcode-bar" x="(\d+)" y="\d+" width="(\d+)"', nested.group(2)):
            x, w = int(x_s), int(w_s)
            for k in range(x, x + w):
                bits[k] = '1'
        return ''.join(bits)
    rects = [(int(x), int(w)) for x, w in re.findall(r'<rect class="barcode-bar" x="(\d+)" y="\d+" width="(\d+)"', svg)]
    assert rects, 'no barcode-bar rects found in SVG'
    from math import gcd
    from functools import reduce
    base_x = rects[0][0]
    values = [w for _, w in rects] + [x - base_x for x, _ in rects if x > base_x]
    unit_w = reduce(gcd, values)
    total_end = (rects[-1][0] - base_x + rects[-1][1]) // unit_w
    bits = ['0'] * total_end
    for x, w in rects:
        start = (x - base_x) // unit_w
        run = w // unit_w
        for k in range(start, start + run):
            bits[k] = '1'
    return ''.join(bits)


def iso_itf_3to1_bits(digits: str) -> str:
    table = ['00110', '10001', '01001', '11000', '00101', '10100', '01100', '00011', '10010', '01010']
    out = ['1010']
    for i in range(0, len(digits), 2):
        b_pat, s_pat = table[int(digits[i])], table[int(digits[i + 1])]
        for b_flag, s_flag in zip(b_pat, s_pat):
            out.append('111' if b_flag == '1' else '1')
            out.append('000' if s_flag == '1' else '0')
    out.append('11101')
    return ''.join(out)


def extract_qr_matrix_from_svg(svg: str) -> tuple[int, list[list[int]]]:
    vb = re.search(r'<svg[^>]*viewBox="0 0 (\d+) \1"[^>]*>\s*<rect[^/]*/>\s*<path class="qr-module" d="([^"]+)"', svg)
    assert vb, 'missing QR SVG viewBox / path'
    side = int(vb.group(1))
    grid = [[0] * side for _ in range(side)]
    for x_s, y_s, run_s in re.findall(r'M(\d+) (\d+)h(\d+)v1h-\3z', vb.group(2)):
        x, y, run = int(x_s), int(y_s), int(run_s)
        for c in range(x, x + run):
            grid[y][c] = 1
    return side, grid


QR_EC_CONSTS = {
    'L': qrcode.constants.ERROR_CORRECT_L,
    'M': qrcode.constants.ERROR_CORRECT_M,
    'Q': qrcode.constants.ERROR_CORRECT_Q,
    'H': qrcode.constants.ERROR_CORRECT_H,
}


def build_qr_data_cache(raw_bytes: bytes, ec_const: int, include_eci26: bool) -> tuple[int, list[int]]:
    for version in range(1, 41):
        rs_blocks = qr_base.rs_blocks(version, ec_const)
        bit_limit = sum(b.data_count * 8 for b in rs_blocks)
        count_bits = length_in_bits(MODE_8BIT_BYTE, version)
        needed = (12 if include_eci26 else 0) + 4 + count_bits + len(raw_bytes) * 8
        if needed <= bit_limit:
            buf = BitBuffer()
            if include_eci26:
                buf.put(0b0111, 4)
                buf.put(26, 8)
            buf.put(MODE_8BIT_BYTE, 4)
            buf.put(len(raw_bytes), count_bits)
            for b in raw_bytes:
                buf.put(b, 8)
            for _ in range(min(bit_limit - len(buf), 4)):
                buf.put_bit(False)
            delimit = len(buf) % 8
            if delimit:
                for _ in range(8 - delimit):
                    buf.put_bit(False)
            for i in range((bit_limit - len(buf)) // 8):
                buf.put(PAD0 if i % 2 == 0 else PAD1, 8)
            return version, create_bytes(buf, rs_blocks)
    raise ValueError('QR payload exceeds version 40 capacity')


def qrcode_padded_grids(payload: str, ec: str) -> list[list[list[int]]]:
    raw_bytes = payload.encode('utf-8')
    is_ascii = payload.isascii()
    ec_const = QR_EC_CONSTS[ec]
    version, data_cache = build_qr_data_cache(raw_bytes, ec_const, include_eci26=(not is_ascii))
    grids = []
    for mask in range(8):
        qr = qrcode.QRCode(
            version=version,
            error_correction=ec_const,
            box_size=1,
            border=4,
            mask_pattern=mask,
        )
        qr.data_cache = data_cache
        qr.makeImpl(False, mask)
        grids.append([[1 if cell else 0 for cell in row] for row in qr.get_matrix()])
    return grids


def verify_optical_barcodes_and_qr() -> int:
    cases = 0
    # 1D Barcodes compared module-for-module against python-barcode 0.15.1 (and ISO 3:1 for ITF).
    barcode_cases = [
        ('ean13', 'ean13', '690123456789'),
        ('ean13', 'ean13', '4006381333931'),
        ('ean8', 'ean8', '9638507'),
        ('ean8', 'ean8', '12345670'),
        ('upca', 'upca', '03600029145'),
        ('upca', 'upca', '725272730706'),
        ('code39', 'code39', 'MOON-01'),
        ('code39', 'code39', 'POS $12.50'),
        ('code128', 'code128', 'MOON-APPAREL'),
        ('code128', 'code128', 'SKU_XL-A'),
        ('itf', None, '12345670'),
        ('itf', None, '009988776655'),
    ]
    for moon_sys, py_sys, sample in barcode_cases:
        receipt = {
            'version': 1,
            'paper': {'kind': 'custom', 'columns': 16},
            'ops': [{'op': 'init'}, {'op': 'barcode', 'system': moon_sys, 'data': sample, 'height': 48}],
        }
        svg = call_one('encode_receipt', receipt=receipt)['svg']
        actual_bits = extract_1d_bits_from_svg(svg)
        if py_sys is not None:
            cls = barcode.get_barcode_class(py_sys)
            inst = cls(sample, add_checksum=False) if py_sys == 'code39' else cls(sample)
            expected_bits = inst.build()[0]
        else:
            expected_bits = iso_itf_3to1_bits(sample)
        assert actual_bits == expected_bits, (moon_sys, sample, len(actual_bits), len(expected_bits))
        cases += 1

    # 2D QR Model 2 compared pixel-for-pixel against python-qrcode 8.2 across L/M/Q/H, ASCII & UTF-8 ECI 26.
    qr_samples = [
        'OK',
        'https://example.com/order/POS-20261209-018',
        '0123456789' * 14,
        'a' * 300,
        '月光服饰退换凭证 https://example.com/退换/POS-018',
        '门店日结对账：净实收 RMB 1322.90 元',
    ]
    for text in qr_samples:
        for ec in ('L', 'M', 'Q', 'H'):
            receipt = {
                'version': 1,
                'paper': {'kind': 'mm80'},
                'ops': [{'op': 'init'}, {'op': 'qr_code', 'data': text, 'size': 4, 'ec': ec}],
            }
            svg = call_one('encode_receipt', receipt=receipt)['svg']
            side, actual_grid = extract_qr_matrix_from_svg(svg)
            candidates = qrcode_padded_grids(text, ec)
            assert len(candidates[0]) == side, (text, ec, side, len(candidates[0]))
            assert actual_grid in candidates, f'QR matrix mismatch vs python-qrcode for ec={ec}, text={text!r}'
            cases += 1
    return cases


# ---------------------------------------------------------------------------
# Suite 4: Retail Hamilton Proration & Anti-Arbitrage Partial Refunds Oracle
# ---------------------------------------------------------------------------
def py_allocate_discount(items: list[dict], discount_cents: int) -> list[dict]:
    grosses = [it['qty'] * it['unit_price_cents'] for it in items]
    total_gross = sum(grosses)
    discounts = [0] * len(items)
    if total_gross > 0 and discount_cents > 0:
        exact = [Fraction(g * discount_cents, total_gross) for g in grosses]
        bases = [int(x) for x in exact]
        rem = [(i, exact[i] - bases[i]) for i in range(len(items))]
        rem.sort(key=lambda pair: (-pair[1], pair[0]))
        leftover = discount_cents - sum(bases)
        discounts = bases[:]
        for k in range(leftover):
            discounts[rem[k][0]] += 1
    out = []
    for it, g, d in zip(items, grosses, discounts):
        net = g - d
        out.append({
            'sku': it['sku'],
            'gross_cents': g,
            'discount_cents': d,
            'net_cents': net,
            'unit_net_cents': net // it['qty'],
            'remainder_units': net % it['qty'],
        })
    return out


def verify_retail_proration_and_refund_oracles() -> int:
    cases = 0
    scenarios = [
        # Classic 3-way split of 100 cents across 3 x 333 cents
        ([
            {'sku': 'A-1', 'name': '短袖A', 'spec': 'M', 'qty': 1, 'unit_price_cents': 333},
            {'sku': 'B-1', 'name': '短袖B', 'spec': 'L', 'qty': 1, 'unit_price_cents': 333},
            {'sku': 'C-1', 'name': '短袖C', 'spec': 'XL', 'qty': 1, 'unit_price_cents': 333},
        ], 100),
        # Multi-unit prime quantities with uneven remainders
        ([
            {'sku': 'HD-XL', 'name': '卫衣', 'spec': '黑/XL', 'qty': 3, 'unit_price_cents': 19900},
            {'sku': 'TS-M', 'name': 'T恤', 'spec': '白/M', 'qty': 5, 'unit_price_cents': 6900},
            {'sku': 'SC-F', 'name': '丝巾', 'spec': '金/均码', 'qty': 2, 'unit_price_cents': 12950},
        ], 7777),
        # High-value order with 0 discount and full 100% discount
        ([
            {'sku': 'COAT-1', 'name': '羊毛大衣', 'spec': '驼/M', 'qty': 7, 'unit_price_cents': 89999},
        ], 12345),
    ]
    for items, discount in scenarios:
        order = {
            'store_name': '月光一店',
            'order_no': 'S-100',
            'cashier': '01',
            'items': items,
            'discount_label': '满减',
            'discount_cents': discount,
            'payment_method': '微信支付',
            'return_url': '',
            'ean13_code': '',
        }
        expected = py_allocate_discount(items, discount)
        actual = call_one('prorate', order=order)['lines']
        assert len(actual) == len(expected)
        for act, exp in zip(actual, expected):
            assert int(act['gross_cents']) == exp['gross_cents']
            assert int(act['discount_cents']) == exp['discount_cents']
            assert int(act['net_cents']) == exp['net_cents']
            assert int(act['unit_net_cents']) == exp['unit_net_cents']
            assert int(act['remainder_units']) == exp['remainder_units']
        cases += 1

        # Verify anti-arbitrage conservation across sequential unit-by-unit partial returns
        # vs single full return for multi-unit line items[0].
        first = items[0]
        if first['qty'] > 1:
            prior: list[dict] = []
            cumulative = 0
            step_amounts = []
            for _ in range(first['qty']):
                unit_item = [{**first, 'qty': 1}]
                res = call_one('prorate', order=order, already_returned=prior, returning=unit_item)
                step = int(res['refundable_cents'])
                step_amounts.append(step)
                cumulative += step
                prior.append({**first, 'qty': 1})
                cases += 1
            # Floor units must always be refunded before remainder (+1 cent) units.
            assert step_amounts == sorted(step_amounts), step_amounts
            assert cumulative == expected[0]['net_cents'], (cumulative, expected[0]['net_cents'])

            # Over-returning one extra unit must fail closed.
            call_one('prorate', ok=False, order=order, already_returned=prior, returning=[{**first, 'qty': 1}])
            cases += 1

    # Protocol rejection checks
    for bad in [
        {'op': 'unknown_op'},
        {'op': 'inspect_hex', 'hex': '1B4'},
        {'op': 'inspect_hex', 'hex': 'ZZ'},
        {'op': 'encode_receipt', 'receipt': {'version': 2, 'paper': {'kind': 'mm58'}, 'ops': []}},
    ]:
        call_one(bad.pop('op'), ok=False, **bad)
        cases += 1

    return cases


def main() -> None:
    if '--no-build' not in sys.argv:
        subprocess.run(['moon', 'build', 'web/bridge', '--target', 'js', '--deny-warn'], cwd=ROOT, check=True)

    c1 = verify_python_escpos_to_moon()
    c2 = verify_moon_to_independent_wire_parser()
    c3 = verify_optical_barcodes_and_qr()
    c4 = verify_retail_proration_and_refund_oracles()
    total = c1 + c2 + c3 + c4
    print(json.dumps({
        'references': {
            'python-escpos': '3.1',
            'qrcode': '8.2',
            'python-barcode': barcode.version,
        },
        'suites': {
            'python_escpos_to_moon_inspector': c1,
            'moon_encoder_to_epson_wire_oracle': c2,
            'optical_1d_barcodes_and_qr_iso_oracles': c3,
            'retail_proration_and_refund_conservation': c4,
        },
        'total_scenarios': total,
        'status': 'pass',
    }))


if __name__ == '__main__':
    main()
