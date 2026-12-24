import { useEffect, useState } from 'react';
import { Bookmark, Save, Trash2 } from 'lucide-react';
import { desktopLocalRepo } from '../lib/localPersistence';
import {
  getNoteLanguageLabel,
  getNoteTypography,
  loadNoteLanguageMap,
  removeNoteLanguage,
  saveNoteLanguage,
  suggestNoteLanguage,
  type NoteLanguage,
} from '../lib/noteLanguage';
import { getUiStrings, type UiLocale } from '../lib/uiLocale';
import type { NativeBookmarkRecord, NativeNoteRecord } from '../lib/tauriBridge';

export interface NotesPanelProps {
  bookId: string;
  editionId: string;
  bookTitle: string;
  revision: number;
  uiLocale?: UiLocale;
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
  uiLocale = 'ur',
  backgroundColor,
  surfaceColor,
  textColor,
  secondaryTextColor,
  accentColor,
}: NotesPanelProps) {
  const t = getUiStrings(uiLocale);
  const [notes, setNotes] = useState<NativeNoteRecord[]>([]);
  const [bookmarks, setBookmarks] = useState<NativeBookmarkRecord[]>([]);
  const [draftBody, setDraftBody] = useState('');
  const [draftLang, setDraftLang] = useState<NoteLanguage>('ur');
  const [noteLanguages, setNoteLanguages] = useState<Record<string, NoteLanguage>>(() =>
    loadNoteLanguageMap(),
  );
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
      setNoteLanguages(loadNoteLanguageMap());
    } catch {
      setStatusMessage(t.noteLoadError);
    }
  };

  useEffect(() => {
    void loadData();
  }, [bookId, editionId, revision]);

  const handleSaveNote = async () => {
    const trimmed = draftBody.trim();
    if (!trimmed) return;
    try {
      const saved = await desktopLocalRepo.saveNote({
        id: editingNoteId ?? undefined,
        bookId,
        editionId,
        bodyMarkdown: trimmed,
      });
      const targetId = saved?.id ?? editingNoteId;
      if (targetId) {
        setNoteLanguages(saveNoteLanguage(targetId, draftLang));
      }
      setDraftBody('');
      setEditingNoteId(null);
      setStatusMessage(t.noteSavedToast);
      await loadData();
      setTimeout(() => setStatusMessage(null), 2000);
    } catch {
      setStatusMessage(t.noteSaveError);
    }
  };

  const handleDeleteNote = async (id: string) => {
    try {
      await desktopLocalRepo.deleteNote(id);
      setNoteLanguages(removeNoteLanguage(id));
      if (editingNoteId === id) {
        setEditingNoteId(null);
        setDraftBody('');
      }
      await loadData();
    } catch {
      setStatusMessage(t.noteDeleteError);
    }
  };

  const handleDeleteBookmark = async (id: string) => {
    try {
      await desktopLocalRepo.deleteBookmark(id);
      await loadData();
    } catch {
      setStatusMessage(t.bookmarkDeleteError);
    }
  };

  const composerTypography = getNoteTypography(draftLang);
  const advisoryLang = suggestNoteLanguage(draftBody);
  const showAdvisoryHint = advisoryLang !== null && advisoryLang !== draftLang;

  return (
    <div
      dir={t.dir}
      style={{
        height: '100%',
        overflow: 'auto',
        padding: 14,
        backgroundColor,
        color: textColor,
        fontFamily: 'var(--font-ui)',
        display: 'flex',
        flexDirection: 'column',
        gap: 14,
      }}
    >
      <div>
        <div style={{ fontWeight: 700, fontSize: 15 }}>{t.notesHeading}</div>
        <div style={{ fontSize: 12, color: secondaryTextColor }}>
          <bdi>{bookTitle}</bdi>
        </div>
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
        <div
          role="group"
          aria-label={t.noteLanguageLabel}
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: 8,
          }}
        >
          <span style={{ fontSize: 12, color: secondaryTextColor }}>{t.noteLanguageLabel}</span>
          <div style={{ display: 'inline-flex', gap: 4 }}>
            {(['ur', 'ar'] as const).map((lang) => {
              const active = draftLang === lang;
              return (
                <button
                  key={lang}
                  type="button"
                  aria-pressed={active}
                  onClick={() => setDraftLang(lang)}
                  style={{
                    padding: '3px 10px',
                    borderRadius: 6,
                    border: `1px solid ${active ? accentColor : 'rgba(128,128,128,0.3)'}`,
                    backgroundColor: active ? accentColor : 'transparent',
                    color: active ? '#ffffff' : textColor,
                    fontFamily: 'var(--font-ui)',
                    fontSize: 12,
                    whiteSpace: 'nowrap',
                    cursor: 'pointer',
                  }}
                >
                  {getNoteLanguageLabel(lang)}
                </button>
              );
            })}
          </div>
        </div>

        <textarea
          dir={composerTypography.dir}
          lang={composerTypography.lang}
          aria-label={t.noteSave}
          placeholder={
            draftLang === 'ar'
              ? 'اكتب ملاحظتك حول هذا الكتاب…'
              : 'اس کتاب کے بارے میں اپنا نوٹ لکھیں…'
          }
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
            fontFamily: composerTypography.fontFamily,
            fontSize: composerTypography.fontSize,
            lineHeight: composerTypography.lineHeight,
            textAlign: composerTypography.textAlign,
            unicodeBidi: composerTypography.unicodeBidi,
            boxSizing: 'border-box',
          }}
        />

        {showAdvisoryHint && (
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 8,
              fontSize: 11.5,
              color: secondaryTextColor,
            }}
          >
            <span>{t.advisoryUrduHint}</span>
            <button
              type="button"
              onClick={() => setDraftLang(advisoryLang)}
              style={{
                background: 'transparent',
                border: 'none',
                padding: 0,
                color: accentColor,
                fontFamily: 'var(--font-ui)',
                fontSize: 11.5,
                cursor: 'pointer',
                textDecoration: 'underline',
              }}
            >
              {t.switchToLabelPrefix}
              {getNoteLanguageLabel(advisoryLang)}
            </button>
          </div>
        )}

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
              fontFamily: 'var(--font-ui)',
              fontSize: 12,
              whiteSpace: 'nowrap',
              cursor: 'pointer',
            }}
          >
            <Save size={13} />
            {editingNoteId ? t.noteSaveChanges : t.noteSave}
          </button>
          {statusMessage && (
            <span style={{ fontSize: 12, color: secondaryTextColor }}>{statusMessage}</span>
          )}
        </div>
      </div>

      <section style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
        <div style={{ fontSize: 13, fontWeight: 600 }}>
          {t.savedNotesHeading} (<bdi>{notes.length}</bdi>)
        </div>
        {notes.length === 0 ? (
          <div style={{ fontSize: 12, color: secondaryTextColor }}>{t.noSavedNotes}</div>
        ) : (
          notes.map((note) => {
            const noteLang: NoteLanguage = noteLanguages[note.id] ?? 'ur';
            const noteTypography = getNoteTypography(noteLang);
            return (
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
                <div style={{ flex: 1, display: 'flex', flexDirection: 'column', gap: 4 }}>
                  <div style={{ fontSize: 11, color: secondaryTextColor, fontFamily: 'var(--font-ui)' }}>
                    {getNoteLanguageLabel(noteLang)}
                  </div>
                  <button
                    type="button"
                    dir={noteTypography.dir}
                    lang={noteTypography.lang}
                    onClick={() => {
                      setEditingNoteId(note.id);
                      setDraftBody(note.body_markdown);
                      setDraftLang(noteLang);
                    }}
                    style={{
                      background: 'transparent',
                      border: 'none',
                      padding: 0,
                      margin: 0,
                      textAlign: noteTypography.textAlign,
                      unicodeBidi: noteTypography.unicodeBidi,
                      whiteSpace: 'pre-wrap',
                      color: textColor,
                      fontFamily: noteTypography.fontFamily,
                      fontSize: noteTypography.fontSize,
                      lineHeight: noteTypography.lineHeight,
                      cursor: 'pointer',
                    }}
                  >
                    {note.body_markdown}
                  </button>
                </div>
                <button
                  type="button"
                  aria-label={t.deleteNoteAria}
                  title={t.deleteLabel}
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
            );
          })
        )}
      </section>

      <section style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
        <div style={{ fontSize: 13, fontWeight: 600, display: 'flex', alignItems: 'center', gap: 6 }}>
          <Bookmark size={14} color={accentColor} />
          {t.bookmarksHeading} (<bdi>{bookmarks.length}</bdi>)
        </div>
        {bookmarks.length === 0 ? (
          <div style={{ fontSize: 12, color: secondaryTextColor }}>{t.noBookmarks}</div>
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
                <bdi>{bm.label ?? t.savedReferenceFallback}</bdi>
                {bm.pdf_page_no ? (
                  <>
                    {' · '}
                    <bdi>ص {bm.pdf_page_no}</bdi>
                  </>
                ) : null}
              </div>
              <button
                type="button"
                aria-label={t.deleteBookmarkAria}
                title={t.deleteLabel}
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
