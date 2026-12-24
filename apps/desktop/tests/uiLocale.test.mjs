import assert from 'node:assert/strict';
import test from 'node:test';
import {
  getUiLocaleDir,
  getUiStrings,
  isUiLocale,
  loadUiLocale,
  saveUiLocale,
  UI_LOCALES,
} from '../src/lib/uiLocale.ts';

function createMemoryStorage() {
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => {
      data.set(key, String(value));
    },
  };
}

test('UI_LOCALES exposes Urdu, Arabic, and English with correct text direction', () => {
  assert.deepEqual(
    UI_LOCALES.map((l) => l.code),
    ['ur', 'ar', 'en'],
  );
  assert.equal(getUiLocaleDir('ur'), 'rtl');
  assert.equal(getUiLocaleDir('ar'), 'rtl');
  assert.equal(getUiLocaleDir('en'), 'ltr');

  assert.equal(isUiLocale('ur'), true);
  assert.equal(isUiLocale('ar'), true);
  assert.equal(isUiLocale('en'), true);
  assert.equal(isUiLocale('fr'), false);
  assert.equal(isUiLocale(null), false);
});

test('getUiStrings returns complete localized chrome labels for all locales', () => {
  const ur = getUiStrings('ur');
  const ar = getUiStrings('ar');
  const en = getUiStrings('en');

  assert.equal(ur.tabLibrary, 'کتب خانہ');
  assert.equal(ar.tabLibrary, 'المكتبة');
  assert.equal(en.tabLibrary, 'Library');

  for (const [code, strings] of Object.entries({ ur, ar, en })) {
    for (const [key, value] of Object.entries(strings)) {
      assert.equal(typeof value, 'string', `${code}.${key} must be a string`);
      assert.ok(value.length > 0, `${code}.${key} must be non-empty`);
    }
  }
});

test('loadUiLocale and saveUiLocale persist valid choices and default safely to ur', () => {
  const storage = createMemoryStorage();
  assert.equal(loadUiLocale(storage), 'ur');

  saveUiLocale('ar', storage);
  assert.equal(loadUiLocale(storage), 'ar');

  saveUiLocale('en', storage);
  assert.equal(loadUiLocale(storage), 'en');

  storage.setItem('mk_desktop_ui_locale_v1', 'invalid');
  assert.equal(loadUiLocale(storage), 'ur');
});
