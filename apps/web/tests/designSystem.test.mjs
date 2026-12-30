import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const webRoot = path.resolve(import.meta.dirname, '..');

test('design_system.css covers all 4 themes with zero external CDNs and zero forbidden fonts', () => {
  const css = fs.readFileSync(
    path.join(webRoot, 'src/styles/design_system.css'),
    'utf8',
  );

  const cssWithoutComments = css.replace(/\/\*[\s\S]*?\*\//g, '');

  for (const theme of ['light', 'sepia', 'dark', 'amoled']) {
    assert.match(cssWithoutComments, new RegExp(`\\[data-theme='${theme}'\\]`));
  }
  assert.doesNotMatch(cssWithoutComments, /https?:\/\//i, 'design system must not reference external CDNs');
  assert.doesNotMatch(cssWithoutComments, /Noto Nastaliq Urdu/i, 'forbidden Urdu font must never be referenced');
  assert.match(css, /Mehr Nastaliq Web/);
  assert.match(css, /Amiri/);
  assert.match(css, /Noto Sans Arabic/);
  assert.match(css, /Inter/);
  const onAccentMatches = cssWithoutComments.match(/--mk-on-accent:/g) ?? [];
  assert.equal(onAccentMatches.length, 4, 'all 4 themes must define --mk-on-accent for WCAG AA contrast');
});

test('UI primitives enforce ariaLabel on IconButton and expose all Wave 0.2 components', () => {
  const source = fs.readFileSync(
    path.join(webRoot, 'src/components/ui/primitives.tsx'),
    'utf8',
  );

  for (const name of [
    'AppButton',
    'IconButton',
    'SurfaceCard',
    'Badge',
    'Modal',
    'Drawer',
    'SplitPane',
    'Tooltip',
  ]) {
    assert.match(source, new RegExp(`export function ${name}\\b`));
  }
  assert.match(source, /Omit<React\.ButtonHTMLAttributes<HTMLButtonElement>,\s*'aria-label'>/);
  assert.match(source, /ariaLabel:\s*string;/);
  assert.match(source, /role="dialog"/);
  assert.match(source, /role="separator"/);
});
