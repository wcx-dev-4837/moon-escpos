import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const markdown = readFileSync('README.md', 'utf8');
const headingId = title => title.toLowerCase().replaceAll(' ', '-');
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
