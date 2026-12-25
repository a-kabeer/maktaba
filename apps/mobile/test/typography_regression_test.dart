import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_database_provider.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/main.dart';

Map<String, TextStyle?> _allM3Slots(TextTheme t) => {
  'displayLarge': t.displayLarge,
  'displayMedium': t.displayMedium,
  'displaySmall': t.displaySmall,
  'headlineLarge': t.headlineLarge,
  'headlineMedium': t.headlineMedium,
  'headlineSmall': t.headlineSmall,
  'titleLarge': t.titleLarge,
  'titleMedium': t.titleMedium,
  'titleSmall': t.titleSmall,
  'bodyLarge': t.bodyLarge,
  'bodyMedium': t.bodyMedium,
  'bodySmall': t.bodySmall,
  'labelLarge': t.labelLarge,
  'labelMedium': t.labelMedium,
  'labelSmall': t.labelSmall,
};

void main() {
  testWidgets(
    'effective Material 3 TextTheme enforces letterSpacing 0 for all 15 RTL slots and preserves English defaults',
    (tester) async {
      for (final mode in ReaderThemeMode.values) {
        for (final entry in {
          'ur': AppThemeTokens.urduFontFamily,
          'ar': AppThemeTokens.arabicUiFontFamily,
        }.entries) {
          final localeCode = entry.key;
          final expectedFamily = entry.value;

          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('${mode.name}_$localeCode'),
              theme: AppThemeEngine.buildTheme(mode, localeCode: localeCode),
              home: Builder(
                builder: (context) {
                  final slots = _allM3Slots(Theme.of(context).textTheme);
                  expect(slots, hasLength(15));
                  for (final slot in slots.entries) {
                    expect(
                      slot.value?.fontFamily,
                      expectedFamily,
                      reason: '${mode.name}/$localeCode ${slot.key} fontFamily',
                    );
                    expect(
                      slot.value?.letterSpacing,
                      0.0,
                      reason:
                          '${mode.name}/$localeCode ${slot.key} letterSpacing',
                    );
                    if (localeCode == 'ur' &&
                        (slot.key == 'titleMedium' ||
                            slot.key == 'titleSmall' ||
                            slot.key.startsWith('body') ||
                            slot.key.startsWith('label'))) {
                      expect(
                        slot.value?.height,
                        greaterThanOrEqualTo(1.7),
                        reason: '${mode.name}/$localeCode ${slot.key} height',
                      );
                    }
                  }
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
        }
      }

      // English keeps Material 3 defaults intact.
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('light_en'),
          theme: AppThemeEngine.buildTheme(
            ReaderThemeMode.light,
            localeCode: 'en',
          ),
          home: Builder(
            builder: (context) {
              final textTheme = Theme.of(context).textTheme;
              expect(
                textTheme.bodyLarge?.fontFamily,
                AppThemeTokens.englishFontFamily,
              );
              expect(textTheme.bodyLarge?.letterSpacing, 0.5);
              expect(textTheme.bodyMedium?.letterSpacing, 0.25);
              expect(textTheme.bodySmall?.letterSpacing, 0.4);
              expect(textTheme.titleMedium?.letterSpacing, 0.15);
              expect(textTheme.labelLarge?.letterSpacing, 0.1);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
    },
  );

  test(
    'AppThemeEngine RTL helpers enforce locked fonts and letterSpacing 0',
    () {
      for (final mode in ReaderThemeMode.values) {
        final urdu = AppThemeEngine.urduProseStyle(mode);
        expect(urdu.fontFamily, AppThemeTokens.urduFontFamily);
        expect(urdu.letterSpacing, 0.0);

        final arabicRead = AppThemeEngine.arabicReadingStyle(mode);
        expect(arabicRead.fontFamily, AppThemeTokens.arabicReadingFontFamily);
        expect(arabicRead.letterSpacing, 0.0);

        final quran = AppThemeEngine.quranStyle(mode);
        expect(quran.fontFamily, AppThemeTokens.arabicReadingFontFamily);
        expect(quran.letterSpacing, 0.0);

        final hadith = AppThemeEngine.hadithStyle(mode);
        expect(hadith.fontFamily, AppThemeTokens.arabicReadingFontFamily);
        expect(hadith.letterSpacing, 0.0);

        final arabicUi = AppThemeEngine.arabicUiStyle(mode);
        expect(arabicUi.fontFamily, AppThemeTokens.arabicUiFontFamily);
        expect(arabicUi.letterSpacing, 0.0);
      }

      final urUi = AppThemeEngine.uiStyleFor(
        ReaderThemeMode.light,
        localeCode: 'ur',
        fontWeight: FontWeight.w600,
      );
      expect(urUi.fontFamily, AppThemeTokens.urduFontFamily);
      expect(urUi.letterSpacing, 0.0);
      expect(urUi.height, 1.7);
      expect(urUi.fontVariations, isNull);

      final arUi = AppThemeEngine.uiStyleFor(
        ReaderThemeMode.light,
        localeCode: 'ar',
        fontWeight: FontWeight.w600,
      );
      expect(arUi.fontFamily, AppThemeTokens.arabicUiFontFamily);
      expect(arUi.letterSpacing, 0.0);
      expect(arUi.fontVariations?.single.axis, 'wght');
      expect(arUi.fontVariations?.single.value, 600.0);

      final enUi = AppThemeEngine.uiStyleFor(
        ReaderThemeMode.light,
        localeCode: 'en',
        fontWeight: FontWeight.w600,
      );
      expect(enUi.fontFamily, AppThemeTokens.englishFontFamily);
      expect(enUi.fontVariations?.single.axis, 'wght');
      expect(enUi.fontVariations?.single.value, 600.0);

      expect(
        const AppLocalizations('ur').signInWithEmailLabel,
        'ای میل سے داخل ہوں',
      );
      expect(
        const AppLocalizations('ar').signInWithEmailLabel,
        'تسجيل الدخول بالبريد الإلكتروني',
      );
      expect(
        const AppLocalizations('en').signInWithEmailLabel,
        'Sign in with email',
      );
    },
  );

  testWidgets(
    'critical Urdu UI widgets resolve Mehr Nastaliq Web with letterSpacing 0 and RTL direction',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeEngine.buildTheme(
            ReaderThemeMode.light,
            localeCode: 'ur',
          ),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Column(
                children: [
                  const Text('محفوظ رکھنے کے لیے'),
                  OutlinedButton(
                    onPressed: () {},
                    child: const Text('ای میل سے داخل ہوں'),
                  ),
                  ChoiceChip(
                    label: const Text('عربی'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                  SwitchListTile(
                    title: const Text('عربی ہندسے (٠-٩)'),
                    subtitle: const Text('اعراب چھپائیں'),
                    value: false,
                    onChanged: (_) {},
                  ),
                  const ListTile(
                    title: Text('صحیح البخاری'),
                    subtitle: Text('خودکار محفوظ نشست'),
                  ),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.tune_outlined),
                    label: 'نوٹس و ترتیبات',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.search_outlined),
                    label: 'تلاش',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final sample in [
        'محفوظ رکھنے کے لیے',
        'ای میل سے داخل ہوں',
        'عربی',
        'عربی ہندسے (٠-٩)',
        'اعراب چھپائیں',
        'صحیح البخاری',
        'خودکار محفوظ نشست',
        'نوٹس و ترتیبات',
      ]) {
        final element = tester.element(find.text(sample));
        final resolved = DefaultTextStyle.of(element).style;
        expect(
          resolved.fontFamily,
          AppThemeTokens.urduFontFamily,
          reason: '$sample fontFamily',
        );
        expect(
          resolved.letterSpacing,
          0.0,
          reason: '$sample letterSpacing',
        );
        expect(
          Directionality.of(element),
          TextDirection.rtl,
          reason: '$sample textDirection',
        );
      }
    },
  );

  testWidgets(
    'autosave session label follows active locale without rewriting stored DB name',
    (tester) async {
      final database = LocalUserDatabase.inMemory();
      addTearDown(database.close);

      // Seed an autosave session previously saved while locale was English.
      database.upsertReadingSession(
        const ReadingSessionRow(
          id: 'mobile-autosave',
          name: 'Autosaved session',
          tabsJson:
              '[{"book_id":"b-bukhari","edition_id":"ed-1","passage_id":"p-1","volume":1,"page":3,"mode":"unicode","scroll_ratio":0.0}]',
          activeTabIndex: 0,
          isAutosave: true,
          updatedAt: '2026-12-25T09:00:00Z',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localUserDatabaseProvider.overrideWith((ref) async => database),
          ],
          child: const MaktabatulKabeerApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.tune_outlined));
      await tester.pumpAndSettle();

      // Default locale is Urdu: must display Urdu label, not stored English.
      await tester.scrollUntilVisible(find.text('خودکار محفوظ نشست'), 200);
      expect(find.text('خودکار محفوظ نشست'), findsOneWidget);
      expect(find.text('Autosaved session'), findsNothing);

      // Switch to Arabic.
      await tester.drag(find.byType(ListView).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('locale_ar')));
      await tester.tap(find.byKey(const Key('locale_ar')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('جلسة محفوظة تلقائياً'), 200);
      expect(find.text('جلسة محفوظة تلقائياً'), findsOneWidget);
      expect(find.text('Autosaved session'), findsNothing);

      // Switch to English.
      await tester.drag(find.byType(ListView).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('locale_en')));
      await tester.tap(find.byKey(const Key('locale_en')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Autosaved session'), 200);
      expect(find.text('Autosaved session'), findsOneWidget);

      // Stored SQLite row must remain unmodified.
      expect(database.getAutosaveReadingSession()?.name, 'Autosaved session');
    },
  );

  testWidgets(
    'Phase 3 & 4: library/search styles follow script/locale and root Directionality reaches AlertDialog overlays',
    (tester) async {
      final database = LocalUserDatabase.inMemory();
      addTearDown(database.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localUserDatabaseProvider.overrideWith((ref) async => database),
          ],
          child: const MaktabatulKabeerApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Arabic book author uses Noto Sans Arabic; Urdu book author uses Mehr Nastaliq Web.
      final arAuthorWidget = tester.widget<Text>(
        find.text('\u2068الإمام محمد بن إسماعيل البخاري\u2069'),
      );
      expect(
        arAuthorWidget.style?.fontFamily,
        AppThemeTokens.arabicUiFontFamily,
      );
      final urAuthorWidget = tester.widget<Text>(
        find.text('\u2068مولانا سید احمد رضا بجنوری\u2069'),
      );
      expect(urAuthorWidget.style?.fontFamily, AppThemeTokens.urduFontFamily);
      expect(urAuthorWidget.style?.letterSpacing, 0.0);

      // Search tab count follows active Urdu locale.
      await tester.tap(find.byIcon(Icons.search_outlined));
      await tester.pumpAndSettle();
      final countWidget = tester.widget<Text>(
        find.text(
          const AppLocalizations('ur').searchResultsCount(
            0,
            numeralStyle: CitationNumeralStyle.arabicIndic,
          ),
        ),
      );
      expect(countWidget.style?.fontFamily, AppThemeTokens.urduFontFamily);
      expect(countWidget.style?.letterSpacing, 0.0);

      // Reader AlertDialog inherits RTL from MaterialApp.builder.
      await tester.tap(find.byIcon(Icons.menu_book_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.note_add_outlined));
      await tester.pumpAndSettle();
      expect(
        Directionality.of(tester.element(find.byType(AlertDialog))),
        TextDirection.rtl,
      );
      await tester.tap(find.text('منسوخ'));
      await tester.pumpAndSettle();

      // Switching locale to English flips overlay AlertDialog to LTR.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MainShellScreen)),
      );
      container.read(localeCodeProvider.notifier).state = 'en';
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.note_add_outlined));
      await tester.pumpAndSettle();
      expect(
        Directionality.of(tester.element(find.byType(AlertDialog))),
        TextDirection.ltr,
      );
    },
  );
}
