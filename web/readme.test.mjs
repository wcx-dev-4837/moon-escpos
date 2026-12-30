import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, statSync } from 'node:fs';

const markdown = readFileSync('README.md', 'utf8');
const headingId = title => title.toLowerCase().replace(/[^\p{L}\p{N}_ -]/gu, '').replaceAll(' ', '-');
const sections = [
  ['三分钟演示', 'demo', '三分钟演示'],
  ['安装与最小示例', 'install', '安装与最小示例'],
  ['测试与协议范围', 'ci-checks', '验证与深入使用'],
];

test('README Chinese TOC targets unique ASCII headings without HTML anchors', () => {
  const toc = markdown.split(/^## /m, 1)[0];
  const links = [...toc.matchAll(/\[([^\]\n]+)\]\(#([^)]+)\)/g)];
  assert.deepEqual(links.map(([, label, id]) => [label, id]),
    sections.map(([label, id]) => [label, id]));

  // Mooncakes looks up the encoded fragment verbatim. Prefer simple ASCII slugs.
  const ids = [...markdown.matchAll(/^## (.+)$/gm)].map(([, title]) => headingId(title));
  for (const [, id] of markdown.matchAll(/\]\(#([^)]+)\)/g)) {
    assert.match(id, /^[a-z0-9-]+$/);
    assert.equal(ids.filter(h => h === id).length, 1, id);
    assert.ok(!markdown.includes('<a id="' + id + '">'), 'duplicate anchor ' + id);
  }
});

test('README keeps the previous Chinese GitHub links beside the corresponding sections', () => {
  for (const [, id, alias] of sections) {
    const marker = '<a id="' + alias + '"></a>';
    const parts = markdown.split(marker);
    assert.equal(parts.length, 2, alias);
    const heading = parts[1].trimStart().match(/^## (.+)/);
    assert.ok(heading, alias);
    assert.equal(headingId(heading[1]), id);
  }
});

test('README opens project files and sections on the GitHub tag matching moon.mod', () => {
  const [, version] = readFileSync('moon.mod', 'utf8').match(/^version = "([^"]+)"/m);
  const repo = 'https://github.com/wcx-dev-4837/moon-escpos/';
  const prefix = new URL('blob/v' + version + '/', repo);
  const destinations = new Set();
  for (const [, href] of markdown.matchAll(/\]\(([^)\s]+)\)/g)) {
    if (href.startsWith('#')) continue;
    // Mooncakes rewrites relative files to the raw /source/ host, losing section navigation.
    assert.ok(href.startsWith('https://'), 'Relative README target: ' + href);
    const url = new URL(href);
    assert.notEqual(url.hostname, 'assets.mooncakes.io', href);
    if (!href.startsWith(repo) || href.startsWith(repo + 'actions/')) continue;
    if (href.startsWith(repo + 'releases/')) {
      assert.equal(href, repo + 'releases/tag/v' + version);
      continue;
    }
    assert.ok(url.href.startsWith(prefix.href), href);
    const file = decodeURIComponent(url.pathname.slice(prefix.pathname.length));
    assert.ok(statSync(file).isFile(), href);
    if (!url.hash) continue;
    const id = decodeURIComponent(url.hash.slice(1));
    const source = readFileSync(file, 'utf8');
    const headings = [...source.matchAll(/^#+ (.+)$/gm)].map(([, title]) => headingId(title));
    assert.ok(headings.includes(id) || source.includes('<a id="' + id + '">'), href);
    destinations.add(file + '#' + id);
  }
  assert.ok(destinations.has('docs/VERIFICATION.md#checklist'));
  assert.ok(destinations.has('docs/VERIFICATION.md#场景四--按原单退款'));
});
