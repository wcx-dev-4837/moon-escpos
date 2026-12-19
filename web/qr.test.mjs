import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { render } from '../_build/site/bridge.mjs';
import examples from '../_build/site/examples.mjs';

// Independent fixtures from python-qrcode 8.3.1. Byte mode, M, all eight masks,
// including the four-module white border. Compare pixels, not SVG formatting.
const fixtures = [
  [14, 29, [
    '494860bb42e40ebf7c4109b036055927a7a0a8042b3e57c086f5ec75477ffba2',
    '2628acd22da5303f29303cc6d86892201a55c251d77a390210bdbfec1972f9d8',
    '7e23165cd5ad326d7fadd0a23fcccae2628dc2a1afaf2690653ca0ffd3bca554',
    'b3e614e1a4c8a5a8778f2391603e12043a5798a2245c999fbd02f242686a6940',
    '5cb1cca337faa1bbfe75c1ce4423f79abd6db22225718d24ac4d92dc9f918fb7',
    'df413c985739ebac2a971743bece836c4adb7716d70390e1819b4abcb2079ae1',
    '94940d4c165dd1797b6c429242cc28da570084d7e26119dabbf9132f5c5dfce0',
    'e113777c2188a585c8efa5f8a3c5c41e0d71351dabe5a4b476da6996522ce5da',
  ]],
  [140, 57, [
    '1503fc586dc0f0a63e1f884084976b7d26522d009aa50cc75701cd79289f62c9',
    '5a7f00944281965517323efa5ac84e3579676ade0dda4c32fed6d023b9f84640',
    'ed4118736ebddce2d253ba0385625cc51d086c2218ad8cb721c243f54bc69a31',
    'c0fb5eae96f8800be52180ccaf0b4f010d510abf2c9633f100ba3ba3c174b46e',
    '7a78fe18a65ed438de16615e49d240c824397a4f5821c3bf1b04501f11cb0510',
    '058b5abd9df4a2641760b6f06d01644ea8b89383e5475794f90490c9afd112b8',
    '92572a01772dae941e4276463a8b920f8e3654e6105213e090272b981e0c7e43',
    '7159bb68125b577d80b9189cfd8e08a28ed7969e9b3a42e35b88c2ca29195162',
  ]],
  [2331, 185, [
    '6f24f77ce55aec0116454553393a2445221e87b6829bc5fd3b29716e2d2e8214',
    '950d856a3783afa19a458debc778593c5c18f79d75d590814060f3cafc719788',
    '0cf3352d642af484925988cdeef647d44d9dd025f92fb47aac7848418f31ec47',
    'f2f486ef9c7f5d25c6c812dc5fade7a6686f0d618f3f0ef74139d8d5f011aac9',
    'd631276a5f87af825a7c7dc82c02ba80305bd5268e060f4f29a67fc47ce0ef0f',
    'c08d7f6b851994c82460611e2992664bc5650d86e6549ee606e8def241b79cce',
    '52d01250213d4f0d04abb6ffc33a197de888da2d17027d6df4a9584cd9ae6eef',
    'e82935ec80a1d6e3a3181080df14f3b29abc81643a1eff1a4a65f177b7165d7a',
  ]],
];

for (const [bytes, width, hashes] of fixtures) {
  test('SVG encodes a standard QR matrix for ' + bytes + ' bytes', () => {
    const raw = JSON.stringify({ ...examples.sale, return_url: 'a'.repeat(bytes) });
    const { svg } = JSON.parse(render('sale', '58mm', raw));
    const path = svg.match(/<path class="qr-module" d="([^"]+)"/)?.[1];
    assert.ok(path, 'missing QR module runs');
    const pixels = new Uint8Array(width ** 2);
    for (const [, x, y, length] of path.matchAll(/M(\d+) (\d+)h(\d+)v1h-\3z/g)) {
      const start = Number(y) * width + Number(x);
      pixels.fill(1, start, start + Number(length));
    }
    assert.ok(hashes.includes(createHash('sha256').update(pixels).digest('hex')));
  });
}
