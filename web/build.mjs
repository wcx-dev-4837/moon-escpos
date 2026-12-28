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
