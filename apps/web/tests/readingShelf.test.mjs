import test from 'node:test';
import assert from 'node:assert/strict';
import {
  MAX_RECENT_READS,
  makeBookShelfKey,
  readFavoriteKeys,
  readRecentReads,
  recordRecentRead,
  toggleFavoriteKey,
} from '../src/lib/readingShelf.ts';

function createMemoryStorage() {
  const map = new Map();
  return {
    getItem: (k) => map.get(k) ?? null,
    setItem: (k, v) => map.set(k, v),
  };
}

test('recordRecentRead deduplicates, orders newest-first, and caps length', () => {
  const storage = createMemoryStorage();
  assert.deepEqual(readRecentReads(storage), []);

  recordRecentRead({ bookId: 'b1', editionId: 'e1', volumeNo: 1, pageNo: 3, updatedAt: 100 }, storage);
  recordRecentRead({ bookId: 'b2', editionId: 'e1', volumeNo: 1, pageNo: 7, updatedAt: 200 }, storage);
  recordRecentRead({ bookId: 'b1', editionId: 'e1', volumeNo: 1, pageNo: 12, updatedAt: 300 }, storage);

  const recents = readRecentReads(storage);
  assert.equal(recents.length, 2);
  assert.equal(recents[0].bookId, 'b1');
  assert.equal(recents[0].pageNo, 12);
  assert.equal(recents[1].bookId, 'b2');

  for (let i = 0; i < MAX_RECENT_READS + 4; i++) {
    recordRecentRead({ bookId: `book-${i}`, editionId: 'e1', volumeNo: 1, pageNo: 1, updatedAt: 400 + i }, storage);
  }
  assert.equal(readRecentReads(storage).length, MAX_RECENT_READS);
});

test('toggleFavoriteKey adds and removes book edition keys cleanly', () => {
  const storage = createMemoryStorage();
  const key = makeBookShelfKey('rich-ur-001', 'ed-rich-1');
  assert.deepEqual(readFavoriteKeys(storage), []);

  assert.deepEqual(toggleFavoriteKey('rich-ur-001', 'ed-rich-1', storage), [key]);
  assert.deepEqual(readFavoriteKeys(storage), [key]);

  assert.deepEqual(toggleFavoriteKey('rich-ur-001', 'ed-rich-1', storage), []);
  assert.deepEqual(readFavoriteKeys(storage), []);
});
