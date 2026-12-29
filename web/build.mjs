// Keep the deployable directory limited to static files and compiled JS.
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('../', import.meta.url)));
execFileSync('moon', ['build', 'web/bridge', '--target', 'js', '--release'], { stdio: 'inherit' });
const site = '_build/site';
mkdirSync(site, { recursive: true });
for (const name of ['demo.mjs', 'demo-ui.mjs', 'app.mjs', 'history.mjs', 'retail.mjs', 'storage.mjs', 'edit-form.mjs', 'store.mjs', 'store-ui.mjs', 'reconcile.mjs', 'reconcile-ui.mjs', 'backup.mjs', 'backup-ui.mjs', 'catalog.mjs', 'catalog-ui.mjs', 'printer.mjs', 'logo.svg']) {
  copyFileSync('web/' + name, site + '/' + name);
}
copyFileSync('_build/js/release/build/web/bridge/bridge.js', site + '/bridge.mjs');

// Follow the actual compiler artifacts, even with a non-default MoonBit installation.
function licenseDialog() {
  const { packages } = JSON.parse(readFileSync('_build/js/release/build/all_pkgs.json', 'utf8'));
  const artifact = packages.find(pkg => pkg.root === 'moonbitlang/core')?.artifact;
  const core = artifact?.match(/^(.*)[/\\]_build[/\\]/)?.[1];
  if (!core) throw new Error('Cannot locate MoonBit Core for license attribution');
  const sections = [
    ['moon-escpos · MIT', 'LICENSE'],
    ['MoonBit Core · Apache License 2.0', join(core, 'LICENSE')],
    ['MoonBit Core · NOTICE', join(core, 'NOTICE')],
  ].map(([label, file]) => {
    const text = readFileSync(file, 'utf8');
    if (!text.trim()) throw new Error('Empty license file: ' + file);
    const escaped = text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    return `<details><summary>${label}</summary><pre lang="en">${escaped}</pre></details>`;
  });
  return `<dialog id="licenses" aria-label="开源许可">
    <form method="dialog"><strong>开源许可</strong><button aria-label="关闭许可">关闭</button></form>
    ${sections.join('\n    ')}
  </dialog>`;
}

const licenses = licenseDialog();
const licenseStyle = readFileSync('web/licenses.css', 'utf8');
for (const [html, css] of [['index.html', 'style.css'], ['demo.html', 'demo.css']]) {
  const page = readFileSync('web/' + html, 'utf8');
  if (!page.includes('<!-- licenses -->')) throw new Error('Missing license placeholder in ' + html);
  writeFileSync(site + '/' + html, page.replace('<!-- licenses -->', () => licenses));
  writeFileSync(site + '/' + css, readFileSync('web/' + css, 'utf8') + '\n' + licenseStyle);
}

const examples = {};
for (const name of ['sale', 'return', 'zreport']) {
  examples[name] = JSON.parse(readFileSync('examples/' + name + '.json', 'utf8'));
}
writeFileSync(site + '/examples.mjs', 'export default ' + JSON.stringify(examples) + ';\n');
console.log('Playground built in ' + site);

// Local files cannot fetch sibling ES modules in Chrome. Give the demo's
// flat, static imports bare names and keep the actual module graph intact.
function standaloneDemo() {
  const read = name => readFileSync(site + '/' + name, 'utf8');
  const data = (type, text) => 'data:' + type + ';base64,' + Buffer.from(text).toString('base64');
  const imports = {};
  const dependencies = new Set(['demo-ui.mjs']);
  for (const name of dependencies) {
    const source = read(name).replace(/^(import .+ from )['"]\.\/([\w-]+\.mjs)['"]/gm, (_, prefix, file) => {
      dependencies.add(file);
      return prefix + "'demo/" + file + "'";
    });
    imports['demo/' + name] = data('text/javascript', source);
  }
  const scripts = '<script type="importmap">' + JSON.stringify({ imports }) + '</script>\n' +
    '  <script type="module">import "demo/demo-ui.mjs";</script>';
  return read('demo.html')
    .replaceAll('./logo.svg', data('image/svg+xml', read('logo.svg')))
    .replace('<link rel="stylesheet" href="./demo.css">', () => '<style>' + read('demo.css') + '</style>')
    .replace('<script type="module" src="./demo-ui.mjs"></script>', () => scripts);
}

writeFileSync('_build/demo.html', standaloneDemo());
console.log('Offline demo built in _build/demo.html');
