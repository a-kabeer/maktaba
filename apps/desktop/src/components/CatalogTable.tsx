import React, { useMemo } from 'react';
import {
  createColumnHelper,
  flexRender,
  getCoreRowModel,
  useReactTable,
} from '@tanstack/react-table';
import { BadgeCheck, FileText } from 'lucide-react';
import type { BookRow } from '../lib/api';

const columnHelper = createColumnHelper<BookRow>();

interface CatalogTableProps {
  rows: BookRow[];
  selectedBookId?: string | null;
  onSelectBook?: (book: BookRow) => void;
  accentColor?: string;
}

function formatBookTypeLabel(format: string): string {
  switch (format) {
    case 'unicode':
      return 'متن';
    case 'pdf_only':
      return 'PDF';
    case 'hybrid_pdf_unicode':
      return 'متن + PDF';
    default:
      return 'ڈیجیٹل';
  }
}

export function CatalogTable({
  rows,
  selectedBookId,
  onSelectBook,
  accentColor = '#1B5E20',
}: CatalogTableProps) {
  const columns = useMemo(
    () => [
      columnHelper.accessor('title', {
        header: () => (
          <span style={{ fontFamily: '"Noto Sans Arabic", sans-serif', whiteSpace: 'nowrap' }}>
            الكتاب
          </span>
        ),
        cell: (info) => (
          <span
            dir="auto"
            style={{
              fontFamily: info.row.original.language === 'ur'
                ? '"Mehr Nastaliq Web", sans-serif'
                : '"Amiri", "Noto Sans Arabic", serif',
              fontSize: info.row.original.language === 'ur' ? 20 : 22,
              lineHeight: info.row.original.language === 'ur' ? 2.0 : 1.7,
              fontWeight: 600,
              whiteSpace: 'nowrap',
            }}
          >
            {info.getValue()}
          </span>
        ),
      }),
      columnHelper.accessor('author', {
        header: () => (
          <span style={{ fontFamily: '"Noto Sans Arabic", sans-serif', whiteSpace: 'nowrap' }}>
            المؤلف
          </span>
        ),
        cell: (info) => (
          <span
            dir="auto"
            style={{
              fontFamily: info.row.original.language === 'ur'
                ? '"Mehr Nastaliq Web", sans-serif'
                : '"Amiri", "Noto Sans Arabic", serif',
              fontSize: 18,
              whiteSpace: 'nowrap',
            }}
          >
            {info.getValue()}
          </span>
        ),
      }),
      columnHelper.accessor('bookFormat', {
        header: () => (
          <span style={{ fontFamily: '"Noto Sans Arabic", sans-serif', whiteSpace: 'nowrap' }}>
            قسم
          </span>
        ),
        cell: (info) => (
          <span
            dir="auto"
            style={{
              fontFamily: '"Noto Sans Arabic", "Inter", sans-serif',
              fontSize: 12,
              whiteSpace: 'nowrap',
            }}
          >
            {formatBookTypeLabel(info.getValue())}
          </span>
        ),
      }),
      columnHelper.display({
        id: 'printStatus',
        header: () => (
          <span style={{ fontFamily: '"Noto Sans Arabic", sans-serif', whiteSpace: 'nowrap' }}>
            التحقق
          </span>
        ),
        cell: ({ row }) => {
          const r = row.original;
          // Strict AMD-02 guardrail: never display موافق للمطبوع without verified provenance.
          const verified = r.isPrintVerified && r.hasProvenance;
          return (
            <span
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 6,
                fontSize: 12,
                fontFamily: '"Noto Sans Arabic", sans-serif',
                whiteSpace: 'nowrap',
              }}
            >
              {verified ? (
                <>
                  <BadgeCheck size={14} />
                  <span>موافق للمطبوع</span>
                </>
              ) : (
                <>
                  <FileText size={14} />
                  <span>ترقيم رقمي</span>
                </>
              )}
            </span>
          );
        },
      }),
    ],
    [],
  );

  const table = useReactTable({
    data: rows,
    columns,
    getCoreRowModel: getCoreRowModel(),
  });

  return (
    <div style={{ width: '100%', overflowX: 'auto' }}>
      <table
        style={{
          width: '100%',
          minWidth: 520,
          borderCollapse: 'collapse',
          textAlign: 'start',
        }}
      >
        <thead>
          {table.getHeaderGroups().map((hg) => (
            <tr key={hg.id}>
              {hg.headers.map((h) => (
                <th
                  key={h.id}
                  style={{
                    padding: '10px 14px',
                    borderBottom: '1px solid rgba(128,128,128,0.25)',
                    textAlign: 'start',
                    whiteSpace: 'nowrap',
                  }}
                >
                  {flexRender(h.column.columnDef.header, h.getContext())}
                </th>
              ))}
            </tr>
          ))}
        </thead>
        <tbody>
          {table.getRowModel().rows.map((row) => {
            const isSelected = row.original.bookId === selectedBookId;
            return (
              <tr
                key={row.id}
                onClick={() => onSelectBook?.(row.original)}
                style={{
                  cursor: onSelectBook ? 'pointer' : 'default',
                  backgroundColor: isSelected ? `${accentColor}22` : 'transparent',
                  outline: isSelected ? `1px solid ${accentColor}` : 'none',
                }}
              >
                {row.getVisibleCells().map((cell) => (
                  <td
                    key={cell.id}
                    style={{
                      padding: '10px 14px',
                      borderBottom: '1px solid rgba(128,128,128,0.12)',
                      whiteSpace: 'nowrap',
                    }}
                  >
                    {flexRender(cell.column.columnDef.cell, cell.getContext())}
                  </td>
                ))}
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}
