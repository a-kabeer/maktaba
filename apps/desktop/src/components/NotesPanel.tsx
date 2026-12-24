import { useEffect, useState } from 'react';
import { Bookmark, Save, Trash2 } from 'lucide-react';
import { desktopLocalRepo } from '../lib/localPersistence';
import type { NativeBookmarkRecord, NativeNoteRecord } from '../lib/tauriBridge';

export interface NotesPanelProps {
  bookId: string;
  editionId: string;
  bookTitle: string;
  revision: number;
  backgroundColor: string;
  surfaceColor: string;
  textColor: string;
  secondaryTextColor: string;
  accentColor: string;
}

export function NotesPanel({
  bookId,
  editionId,
  bookTitle,
  revision,
  backgroundColor,
  surfaceColor,
  textColor,
  secondaryTextColor,
  accentColor,
}: NotesPanelProps) {
  const [notes, setNotes] = useState<NativeNoteRecord[]>([]);
  const [bookmarks, setBookmarks] = useState<NativeBookmarkRecord[]>([]);
  const [draftBody, setDraftBody] = useState('');
  const [editingNoteId, setEditingNoteId] = useState<string | null>(null);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);

  const loadData = async () => {
    try {
      const [loadedNotes, loadedBookmarks] = await Promise.all([
        desktopLocalRepo.listNotes(bookId),
        desktopLocalRepo.listBookmarks(bookId),
      ]);
      setNotes(loadedNotes);
      setBookmarks(loadedBookmarks);
    } catch {
      setStatusMessage('محفوظ شدہ تفصیلات لوڈ نہ ہو سکیں۔');
    }
  };

  useEffect(() => {
    void loadData();
  }, [bookId, editionId, revision]);

  const handleSaveNote = async () => {
    const trimmed = draftBody.trim();
    if (!trimmed) return;
    try {
      await desktopLocalRepo.saveNote({
        id: editingNoteId ?? undefined,
        bookId,
        editionId,
        bodyMarkdown: trimmed,
      });
      setDraftBody('');
      setEditingNoteId(null);
      setStatusMessage('نوٹ محفوظ ہو گیا۔');
      await loadData();
      setTimeout(() => setStatusMessage(null), 2000);
    } catch {
      setStatusMessage('نوٹ محفوظ نہ ہو سکا۔');
    }
  };

  const handleDeleteNote = async (id: string) => {
    try {
      await desktopLocalRepo.deleteNote(id);
      if (editingNoteId === id) {
        setEditingNoteId(null);
        setDraftBody('');
      }
      await loadData();
    } catch {
      setStatusMessage('نوٹ حذف نہ ہو سکا۔');
    }
  };

  const handleDeleteBookmark = async (id: string) => {
    try {
      await desktopLocalRepo.deleteBookmark(id);
      await loadData();
    } catch {
      setStatusMessage('بک مارک حذف نہ ہو سکا۔');
    }
  };

  return (
    <div
      dir="rtl"
      style={{
        height: '100%',
        overflow: 'auto',
        padding: 14,
        backgroundColor,
        color: textColor,
        fontFamily: '"Noto Sans Arabic", sans-serif',
        display: 'flex',
        flexDirection: 'column',
        gap: 14,
      }}
    >
      <div>
        <div style={{ fontWeight: 700, fontSize: 15 }}>نوٹس اور بک مارکس</div>
        <div style={{ fontSize: 12, color: secondaryTextColor }}>{bookTitle}</div>
      </div>

      <div
        style={{
          backgroundColor: surfaceColor,
          border: '1px solid rgba(128,128,128,0.2)',
          borderRadius: 8,
          padding: 10,
          display: 'flex',
          flexDirection: 'column',
          gap: 8,
        }}
      >
        <textarea
          dir="rtl"
          lang="ur"
          aria-label="تحقیقی نوٹ لکھیں"
          placeholder="اس کتاب کے بارے میں اپنا نوٹ لکھیں…"
          value={draftBody}
          onChange={(e) => setDraftBody(e.target.value)}
          rows={4}
          style={{
            width: '100%',
            resize: 'vertical',
            border: '1px solid rgba(128,128,128,0.25)',
            borderRadius: 6,
            padding: 8,
            backgroundColor,
            color: textColor,
            fontFamily: 'var(--font-ui)',
            fontSize: 13.5,
            lineHeight: 1.7,
            textAlign: 'right',
            unicodeBidi: 'plaintext',
            boxSizing: 'border-box',
          }}
        />
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
          <button
            type="button"
            onClick={() => void handleSaveNote()}
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '6px 12px',
              borderRadius: 6,
              border: 'none',
              backgroundColor: accentColor,
              color: '#ffffff',
              fontFamily: '"Noto Sans Arabic", sans-serif',
              fontSize: 12,
              cursor: 'pointer',
            }}
          >
            <Save size={13} />
            {editingNoteId ? 'تبدیلی محفوظ کریں' : 'نوٹ محفوظ کریں'}
          </button>
          {statusMessage && (
            <span style={{ fontSize: 12, color: secondaryTextColor }}>{statusMessage}</span>
          )}
        </div>
      </div>

      <section style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
        <div style={{ fontSize: 13, fontWeight: 600 }}>محفوظ نوٹس ({notes.length})</div>
        {notes.length === 0 ? (
          <div style={{ fontSize: 12, color: secondaryTextColor }}>ابھی کوئی نوٹ محفوظ نہیں ہے۔</div>
        ) : (
          notes.map((note) => (
            <div
              key={note.id}
              style={{
                backgroundColor: surfaceColor,
                border: '1px solid rgba(128,128,128,0.2)',
                borderRadius: 6,
                padding: 8,
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'flex-start',
                gap: 8,
              }}
            >
              <button
                type="button"
                dir="rtl"
                onClick={() => {
                  setEditingNoteId(note.id);
                  setDraftBody(note.body_markdown);
                }}
                style={{
                  background: 'transparent',
                  border: 'none',
                  padding: 0,
                  margin: 0,
                  textAlign: 'right',
                  unicodeBidi: 'plaintext',
                  whiteSpace: 'pre-wrap',
                  color: textColor,
                  fontFamily: 'var(--font-ui)',
                  fontSize: 13,
                  lineHeight: 1.65,
                  cursor: 'pointer',
                  flex: 1,
                }}
              >
                {note.body_markdown}
              </button>
              <button
                type="button"
                aria-label="نوٹ حذف کریں"
                title="حذف کریں"
                onClick={() => void handleDeleteNote(note.id)}
                style={{
                  background: 'transparent',
                  border: 'none',
                  color: secondaryTextColor,
                  cursor: 'pointer',
                  padding: 4,
                }}
              >
                <Trash2 size={14} />
              </button>
            </div>
          ))
        )}
      </section>

      <section style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
        <div style={{ fontSize: 13, fontWeight: 600, display: 'flex', alignItems: 'center', gap: 6 }}>
          <Bookmark size={14} color={accentColor} />
          بک مارکس ({bookmarks.length})
        </div>
        {bookmarks.length === 0 ? (
          <div style={{ fontSize: 12, color: secondaryTextColor }}>ابھی کوئی بک مارک نہیں ہے۔</div>
        ) : (
          bookmarks.map((bm) => (
            <div
              key={bm.id}
              style={{
                backgroundColor: surfaceColor,
                border: '1px solid rgba(128,128,128,0.2)',
                borderRadius: 6,
                padding: 8,
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: 8,
              }}
            >
              <div style={{ fontSize: 13 }}>
                {bm.label ?? 'محفوظ حوالہ'}
                {bm.pdf_page_no ? ` · ص ${bm.pdf_page_no}` : ''}
              </div>
              <button
                type="button"
                aria-label="بک مارک حذف کریں"
                title="حذف کریں"
                onClick={() => void handleDeleteBookmark(bm.id)}
                style={{
                  background: 'transparent',
                  border: 'none',
                  color: secondaryTextColor,
                  cursor: 'pointer',
                  padding: 4,
                }}
              >
                <Trash2 size={14} />
              </button>
            </div>
          ))
        )}
      </section>
    </div>
  );
}
