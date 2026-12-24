import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/hadith/passage_anchors.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';
import 'package:maktabatul_kabeer/features/reader/page_mapping_sync.dart';
import 'package:maktabatul_kabeer/features/reader/reader_models.dart';
import 'package:maktabatul_kabeer/features/reader/reader_view.dart';

void main() {
  test('T-016 enforces locked SIL OFL 1.1 fonts and 4 themes from theme_tokens.g.dart', () {
    expect(AppThemeTokens.urduFontFamily, 'Mehr Nastaliq Web');
    expect(AppThemeTokens.arabicReadingFontFamily, 'Amiri');
    expect(AppThemeTokens.arabicUiFontFamily, 'Noto Sans Arabic');
    expect(AppThemeTokens.englishFontFamily, 'Inter');
    expect(AppThemeTokens.urduFontFamily.contains('Noto Nastaliq'), isFalse);

    for (final mode in ReaderThemeMode.values) {
      final t = AppThemeEngine.buildTheme(mode, localeCode: 'ur');
      expect(
        t.scaffoldBackgroundColor,
        AppThemeEngine.paletteFor(mode).background,
      );
    }

    expect(
      stripHarakatForDisplay('بِسْمِ اللَّهِ', hideHarakat: true),
      'بسم الله',
    );
    expect(bidiIsolate('Vol. 1'), '\u2068Vol. 1\u2069');
  });

  test('T-017 strict AMD-02 guardrail blocks unverified print badges', () {
    const missingSig = BookPrintAttestation(
      isPrintVerified: true,
      manifestSignatureVerified: false,
      editionLabel: 'Dar al-Salam Ed. 1',
      publisherId: 'pub_1',
      sourceHash: 'abc123',
    );
    const missingEdition = BookPrintAttestation(
      isPrintVerified: true,
      manifestSignatureVerified: true,
      editionLabel: '   ',
      publisherId: 'pub_1',
      sourceHash: 'abc123',
    );
    const missingBookMeta = BookPrintAttestation(
      isPrintVerified: true,
      bookMetaPrintVerified: false,
      manifestSignatureVerified: true,
      editionLabel: 'Dar al-Salam Ed. 1',
      publisherId: 'pub_1',
      sourceHash: 'abc123',
    );
    const verified = BookPrintAttestation(
      isPrintVerified: true,
      bookMetaPrintVerified: true,
      manifestSignatureVerified: true,
      editionLabel: 'Dar al-Salam Ed. 1',
      publisherId: 'pub_1',
      sourceHash: 'abc123',
    );

    expect(missingSig.canDisplayPrintVerifiedBadge, isFalse);
    expect(missingEdition.canDisplayPrintVerifiedBadge, isFalse);
    expect(missingBookMeta.canDisplayPrintVerifiedBadge, isFalse);
    expect(verified.canDisplayPrintVerifiedBadge, isTrue);
  });

  test(
    'T-018 PassageAnchorResolver resolves edition-aware Hadith & Quran anchors',
    () {
      final resolver = PassageAnchorResolver([
        const PassageAnchor(
          anchorId: 'a1',
          refUri: 'hadith:bukhari:1',
          passageId: 'p-10',
          charOffset: 12,
        ),
        const PassageAnchor(
          anchorId: 'a2',
          refUri: 'hadith:bukhari:1@fath',
          passageId: 'p-14',
          charOffset: 0,
        ),
        const PassageAnchor(
          anchorId: 'a3',
          refUri: 'quran:2:255',
          passageId: 'p-255',
          charOffset: 4,
        ),
      ]);

      expect(
        resolver
            .resolveHadith(
              collectionSlug: 'bukhari',
              number: '1',
              preferredScheme: 'fath',
            )
            .first
            .passageId,
        'p-14',
      );
      expect(
        resolver
            .resolveHadith(
              collectionSlug: 'bukhari',
              number: '1',
              preferredScheme: 'unknown',
            )
            .first
            .passageId,
        'p-10',
      );
      expect(
        resolver
            .resolve(PassageAnchorResolver.quranRefUri(surah: 2, ayah: 255))
            .first
            .charOffset,
        4,
      );
    },
  );

  test(
    'T-019 ICU plural rules cover all 6 Arabic CLDR forms and numeral toggles',
    () {
      const ar = AppLocalizations('ar');
      expect(ar.textDirection, TextDirection.rtl);
      expect(ar.searchResultsCount(0), 'لا توجد نتائج');
      expect(ar.searchResultsCount(1), 'نتيجة واحدة');
      expect(ar.searchResultsCount(2), 'نتيجتان');
      expect(
        ar.searchResultsCount(
          5,
          numeralStyle: CitationNumeralStyle.arabicIndic,
        ),
        '٥ نتائج',
      );
      expect(
        ar.searchResultsCount(15, numeralStyle: CitationNumeralStyle.western),
        '15 نتيجةً',
      );
      expect(
        ar.searchResultsCount(
          100,
          numeralStyle: CitationNumeralStyle.arabicIndic,
        ),
        '١٠٠ نتيجة',
      );

      const en = AppLocalizations('en');
      expect(en.textDirection, TextDirection.ltr);
      expect(en.searchResultsCount(1), '1 result');
      expect(en.searchResultsCount(3), '3 results');

      const unverified = BookPrintAttestation(
        isPrintVerified: true,
        manifestSignatureVerified: false,
        editionLabel: 'Ed. 1',
        publisherId: 'pub_1',
        sourceHash: 'hash',
      );
      final cit = ar.formatHawalaCitation(
        bookTitle: 'صحيح البخاري',
        quoteText: 'إنما الأعمال بالنيات',
        volumeNo: 1,
        printedPageNo: 12,
        attestation: unverified,
        numeralStyle: CitationNumeralStyle.arabicIndic,
      );
      expect(cit.contains('موافق للمطبوع'), isFalse);
      expect(cit.contains('ج ١ ص ١٢'), isTrue);
    },
  );

  test(
    'M-02 mobile navigation, search, reader, and settings copy follows the selected locale with zero jargon',
    () {
      const ur = AppLocalizations('ur');
      expect(ur.appTitle, 'مکتبۃ الکبیر');
      expect(ur.libraryLabel, 'مکتبہ');
      expect(ur.searchHint, 'کتاب یا عبارت تلاش کریں…');
      expect(ur.exactSearchLabel, 'عین عبارت');
      expect(ur.broadSearchLabel, 'وسیع تلاش');
      expect(ur.noMatchingBooksMessage, 'کوئی نتیجہ نہیں ملا۔');
      expect(ur.unknownBookLabel, 'نامعلوم کتاب');
      expect(ur.highlightFallbackLabel, 'نمایاں عبارت');
      expect(ur.lastCitationTitle, 'آخری حوالہ');
      expect(ur.autosaveSessionName, 'خودکار محفوظ نشست');
      expect(ur.previousPageLabel, 'پچھلا صفحہ');
      expect(ur.nextPageLabel, 'اگلا صفحہ');
      expect(ur.zoomInLabel, 'بڑا کریں');
      expect(ur.zoomOutLabel, 'چھوٹا کریں');
      expect(
        ur.pdfPageLabel(14, numeralStyle: CitationNumeralStyle.arabicIndic),
        'پی ڈی ایف صفحہ ١٤',
      );
      expect(
        ur.volumePageLabel(
          1,
          3,
          numeralStyle: CitationNumeralStyle.arabicIndic,
        ),
        'جلد ١ · صفحہ ٣',
      );
      expect(ur.onlineLabel, 'آن لائن');
      expect(ur.offlineLabel, 'آف لائن');
      expect(ur.syncConflictMessage, 'دونوں تبدیلیاں محفوظ کر لی گئی ہیں');
      expect(
        ur.offlineModeMessage,
        'انٹرنیٹ دستیاب نہیں — محفوظ کتب بدستور دستیاب ہیں',
      );
      expect(
        ur.downloadFailedMessage,
        'کتاب ڈاؤن لوڈ نہیں ہو سکی — دوبارہ کوشش کریں',
      );
      expect(ur.themeLabel, 'مطالعے کا انداز');
      expect(ur.languageName('ar'), 'عربی');
      expect(ur.hideHarakatLabel, 'اعراب چھپائیں');

      const ar = AppLocalizations('ar');
      expect(ar.appTitle, 'مكتبة الكبير');
      expect(ar.searchLabel, 'البحث');
      expect(ar.exactSearchLabel, 'مطابقة تامة');
      expect(ar.languageName('ur'), 'الأردية');
      expect(
        ar.pdfPageLabel(14, numeralStyle: CitationNumeralStyle.arabicIndic),
        'صفحة PDF ١٤',
      );
      expect(
        ar.volumePageLabel(
          1,
          3,
          numeralStyle: CitationNumeralStyle.arabicIndic,
        ),
        'ج ١ · ص ٣',
      );

      const en = AppLocalizations('en');
      expect(en.appTitle, 'Maktabatul Kabeer');
      expect(en.notesSettingsLabel, 'Notes / Settings');
      expect(en.themeName(ReaderThemeMode.amoled), 'AMOLED');
      expect(en.pdfPageLabel(14), 'PDF Page 14');
      expect(en.volumePageLabel(1, 3), 'Vol. 1 · p. 3');
    },
  );

  testWidgets(
    'T-020 InteractiveReaderView syncs Unicode↔PDF, renders RTL, footnotes & citation',
    (tester) async {
      String? copiedCitation;
      bool bookmarked = false;

      final sync = PageMappingSynchronizer(const [
        PageMappingEntry(
          pdfEditionId: 'pdf-1',
          pdfPageNo: 14,
          passageId: 'p-1',
          volumeNo: 1,
          printedPageNo: 3,
        ),
      ]);
      expect(sync.pdfPageForPassage('p-1'), 14);
      expect(sync.firstPassageForPdfPage(14), 'p-1');

      const passage = ReaderPassage(
        passageId: 'p-1',
        bookId: 'b-1',
        editionId: 'ed-1',
        language: 'ur',
        bodyDisplay: 'یہ ایک تحقیقی عبارت ہے۔',
        volumeNo: 1,
        printedPageNo: 3,
        attestation: BookPrintAttestation(
          isPrintVerified: false,
          manifestSignatureVerified: false,
        ),
        footnotes: [
          FootnoteItem(
            footnoteId: 'fn-1',
            passageId: 'p-1',
            markerIndex: 1,
            bodyDisplay: 'حوالہ حاشیہ ۱',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeEngine.buildTheme(
            ReaderThemeMode.sepia,
            localeCode: 'ur',
          ),
          home: InteractiveReaderView(
            bookTitle: 'انوار الباری',
            passage: passage,
            themeMode: ReaderThemeMode.sepia,
            localizations: const AppLocalizations('ur'),
            pageSync: sync,
            numeralStyle: CitationNumeralStyle.arabicIndic,
            annotations: AnnotationHooks(
              onToggleBookmark: (_) => bookmarked = true,
              onCopyCitation: (_, c) => copiedCitation = c,
            ),
          ),
        ),
      );

      // Unverified badge must NOT show موافق للمطبوع
      expect(find.textContaining('موافق للمطبوع'), findsNothing);
      // Footnotes panel rendered separately
      expect(find.byKey(const Key('footnotes_panel')), findsOneWidget);
      expect(find.textContaining('حوالہ حاشیہ ۱'), findsOneWidget);

      // Switch Unicode -> PDF synced page 14 (localized Urdu label)
      await tester.tap(find.byIcon(Icons.picture_as_pdf_outlined));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pdf_sync_placeholder')), findsOneWidget);
      expect(find.textContaining('پی ڈی ایف صفحہ ١٤'), findsOneWidget);

      // Bookmark & copy citation hooks
      await tester.tap(find.byIcon(Icons.bookmark_border));
      await tester.tap(find.byIcon(Icons.format_quote_outlined));
      expect(bookmarked, isTrue);
      expect(copiedCitation, isNotNull);
      expect(copiedCitation!.contains('موافق للمطبوع'), isFalse);
    },
  );
}
