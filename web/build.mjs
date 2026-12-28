// Keep the deployable directory limited to static files and compiled JS.
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('../', import.meta.url)));
execFileSync('moon', ['build', 'web/bridge', '--target', 'js', '--release'], { stdio: 'inherit' });
const site = '_build/site';
mkdirSync(site, { recursive: true });
for (const name of ['index.html', 'demo.html', 'demo.css', 'demo.mjs', 'demo-ui.mjs', 'app.mjs', 'history.mjs', 'retail.mjs', 'storage.mjs', 'edit-form.mjs', 'store.mjs', 'store-ui.mjs', 'reconcile.mjs', 'reconcile-ui.mjs', 'backup.mjs', 'backup-ui.mjs', 'catalog.mjs', 'catalog-ui.mjs', 'printer.mjs', 'style.css', 'logo.svg']) {
  copyFileSync('web/' + name, site + '/' + name);
}
copyFileSync('_build/js/release/build/web/bridge/bridge.js', site + '/bridge.mjs');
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
