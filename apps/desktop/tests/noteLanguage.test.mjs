import assert from 'node:assert/strict';
import test from 'node:test';
import {
  getNoteLanguageLabel,
  getNoteTypography,
  loadNoteLanguageMap,
  removeNoteLanguage,
  saveNoteLanguage,
  suggestNoteLanguage,
} from '../src/lib/noteLanguage.ts';

function createMemoryStorage() {
  const data = new Map();
  return {
    getItem: (key) => (data.has(key) ? data.get(key) : null),
    setItem: (key, value) => {
      data.set(key, String(value));
    },
  };
}

test('getNoteTypography maps explicit Urdu and Arabic selections to scoped font tokens', () => {
  const ur = getNoteTypography('ur');
  assert.equal(ur.lang, 'ur');
  assert.equal(ur.dir, 'rtl');
  assert.equal(ur.fontFamily, 'var(--font-urdu-body)');
  assert.equal(ur.textAlign, 'right');
  assert.equal(ur.unicodeBidi, 'plaintext');
  assert.ok(ur.lineHeight >= 2.0);

  const ar = getNoteTypography('ar');
  assert.equal(ar.lang, 'ar');
  assert.equal(ar.dir, 'rtl');
  assert.equal(ar.fontFamily, 'var(--font-arabic-body)');
  assert.equal(ar.textAlign, 'right');
  assert.equal(ar.unicodeBidi, 'plaintext');
  assert.ok(ar.lineHeight >= 1.7);

  assert.equal(getNoteLanguageLabel('ur'), 'اردو');
  assert.equal(getNoteLanguageLabel('ar'), 'عربی');
});

test('suggestNoteLanguage is advisory-only and stays neutral on shared Arabic/Urdu script', () => {
  assert.equal(suggestNoteLanguage(''), null);
  assert.equal(suggestNoteLanguage('   '), null);
  // Shared Arabic-block vocabulary must return null (ambiguous).
  assert.equal(suggestNoteLanguage('علم و حدیث کتاب'), null);
  assert.equal(suggestNoteLanguage('إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ'), null);
  // Urdu-specific orthography yields an advisory 'ur' hint.
  assert.equal(suggestNoteLanguage('یہ کتاب پڑھنے کے لیے بہترین ہے۔'), 'ur');
  assert.equal(suggestNoteLanguage('Mixed note: ص 12, ref [AMD-02] اور اردو حاشیہ'), 'ur');
});

test('note language preferences persist and delete cleanly with memory storage fallback', () => {
  const storage = createMemoryStorage();
  assert.deepEqual(loadNoteLanguageMap(storage), {});

  saveNoteLanguage('note-1', 'ar', storage);
  saveNoteLanguage('note-2', 'ur', storage);
  assert.deepEqual(loadNoteLanguageMap(storage), {
    'note-1': 'ar',
    'note-2': 'ur',
  });

  removeNoteLanguage('note-1', storage);
  assert.deepEqual(loadNoteLanguageMap(storage), {
    'note-2': 'ur',
  });

  // Corrupted storage value fails safe to an empty map.
  storage.setItem('mk_desktop_note_languages_v1', '{not-json');
  assert.deepEqual(loadNoteLanguageMap(storage), {});
});
