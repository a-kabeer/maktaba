import test from 'node:test';
import assert from 'node:assert/strict';
import {
  THEME_BOOT_SCRIPT,
  THEME_STORAGE_KEY,
  WEB_THEME_PREFERENCE_OPTIONS,
  isWebThemePreference,
  readStoredThemePreference,
  resolveEffectiveTheme,
  writeStoredThemePreference,
} from '../src/lib/theme.ts';

test('system preference maps OS dark to dark and OS light to sepia', () => {
  assert.equal(resolveEffectiveTheme('system', true), 'dark');
  assert.equal(resolveEffectiveTheme('system', false), 'sepia');
  assert.equal(resolveEffectiveTheme('light', true), 'light');
  assert.equal(resolveEffectiveTheme('sepia', true), 'sepia');
  assert.equal(resolveEffectiveTheme('dark', false), 'dark');
  assert.equal(resolveEffectiveTheme('amoled', false), 'amoled');
});

test('theme storage helpers default to system and validate stored values', () => {
  const mem = new Map();
  const storage = {
    getItem: (k) => mem.get(k) ?? null,
    setItem: (k, v) => mem.set(k, v),
  };

  assert.equal(readStoredThemePreference(storage), 'system');
  mem.set(THEME_STORAGE_KEY, 'invalid-theme');
  assert.equal(readStoredThemePreference(storage), 'system');

  writeStoredThemePreference('dark', storage);
  assert.equal(readStoredThemePreference(storage), 'dark');
  assert.equal(isWebThemePreference('system'), true);
  assert.equal(isWebThemePreference('foo'), false);
  assert.deepEqual(
    WEB_THEME_PREFERENCE_OPTIONS.map((o) => o.id),
    ['system', 'sepia', 'light', 'dark', 'amoled'],
  );
});

test('boot script applies system-first mapping before paint', () => {
  assert.match(THEME_BOOT_SCRIPT, /prefers-color-scheme:\s*dark/);
  assert.match(THEME_BOOT_SCRIPT, /\?'dark':'sepia'/);
  assert.match(THEME_BOOT_SCRIPT, /data-theme/);
});
