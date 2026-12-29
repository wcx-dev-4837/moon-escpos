import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

test('README section links still resolve when Mooncakes strips HTML anchors', () => {
  const markdown = readFileSync('README.md', 'utf8');
  const headings = new Set([...markdown.matchAll(/^## (.+)$/gm)].map(m => m[1]));
  const fragments = [...markdown.matchAll(/\]\(#([^)]+)\)/g)].map(m => decodeURIComponent(m[1]));
  assert.ok(fragments.length > 0);
  assert.deepEqual(fragments.filter(id => !headings.has(id)), []);
});
