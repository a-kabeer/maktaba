import assert from 'node:assert/strict';
import test from 'node:test';
import {
  formatQuranCitationKey,
  isValidQuranAyahRef,
} from '../src/v12_quran_hadith.ts';
import {
  formatGroundedCitationTag,
  validateGroundedAnswer,
} from '../src/v12_grounded_ai.ts';

test('MKB-17 validates Quran ayah coordinates and formats canonical keys', () => {
  assert.equal(isValidQuranAyahRef({ surah: 2, ayah: 255, juz: 3, page: 42 }), true);
  assert.equal(isValidQuranAyahRef({ surah: 115, ayah: 1 }), false);
  assert.equal(isValidQuranAyahRef({ surah: 1, ayah: 1, page: 605 }), false);
  assert.equal(formatQuranCitationKey({ surah: 2, ayah: 255 }), 'Q:002:255');
  assert.throws(() => formatQuranCitationKey({ surah: 0, ayah: 1 }));
});

test('MKB-18 enforces strict zero-uncited-answer grounding guardrail', () => {
  assert.deepEqual(
    validateGroundedAnswer({
      question: 'علم کی فضیلت؟',
      answerText: 'علم حاصل کرنا فرض ہے۔',
      citations: [],
      modelId: 'local-llm',
      generatedAtIso: '2026-12-29T12:00:00Z',
    }),
    { valid: false, reason: 'missing_citations' },
  );

  const validCitation = {
    bookId: 'dummy-ur-001',
    editionId: 'ed-syn-1',
    volumeNo: 1,
    printedPageNo: 12,
    passageId: 'dummy-ur-001-p012',
    excerpt: 'علم کی فضیلت',
  };
  assert.deepEqual(
    validateGroundedAnswer({
      question: 'علم کی فضیلت؟',
      answerText: 'علم حاصل کرنا فرض ہے۔',
      citations: [validCitation],
      modelId: 'local-llm',
      generatedAtIso: '2026-12-29T12:00:00Z',
    }),
    { valid: true, reason: 'ok' },
  );
  assert.equal(formatGroundedCitationTag(validCitation), '[dummy-ur-001:v1/p12]');
});
