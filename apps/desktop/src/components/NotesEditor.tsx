import React from 'react';
import { EditorContent, useEditor } from '@tiptap/react';
import StarterKit from '@tiptap/starter-kit';

export function NotesEditor() {
  const editor = useEditor({
    extensions: [StarterKit],
    content: '<p dir="auto">تحقیقی نوٹ یہاں لکھیں…</p>',
  });

  return (
    <div
      dir="rtl"
      lang="ur"
      style={{
        padding: 16,
        fontFamily: '"Mehr Nastaliq Web", sans-serif',
        fontSize: 22,
        fontWeight: 400,
        lineHeight: 2.35,
      }}
    >
      <EditorContent editor={editor} />
    </div>
  );
}
