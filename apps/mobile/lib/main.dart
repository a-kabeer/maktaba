import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';
import 'package:maktabatul_kabeer/features/reader/reader_models.dart';
import 'package:maktabatul_kabeer/features/reader/reader_view.dart';

void main() {
  runApp(const ProviderScope(child: MaktabatulKabeerApp()));
}

class MaktabatulKabeerApp extends ConsumerWidget {
  const MaktabatulKabeerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);

    return MaterialApp(
      title: 'Maktabatul Kabeer',
      debugShowCheckedModeBanner: false,
      theme: AppThemeEngine.buildTheme(themeMode, localeCode: localeCode),
      home: const MainShellScreen(),
    );
  }
}

class MainShellScreen extends ConsumerWidget {
  const MainShellScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabIndex = ref.watch(selectedTabProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final l10n = AppLocalizations(localeCode);
    final palette = AppThemeEngine.paletteFor(themeMode);

    final pages = [
      const _LibraryTab(),
      const _SearchTab(),
      const _ReaderTab(),
      const _NotesSettingsTab(),
    ];

    final labels = switch (localeCode) {
      'ur' => ['مکتبہ', 'تلاش', 'مطالعہ', 'نوٹس و ترتیبات'],
      'ar' => ['المكتبة', 'البحث', 'القراءة', 'الملاحظات'],
      _ => ['Library', 'Search', 'Reader', 'Notes / Settings'],
    };

    return Directionality(
      textDirection: l10n.textDirection,
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(child: IndexedStack(index: tabIndex, children: pages)),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabIndex,
          backgroundColor: palette.surface,
          indicatorColor: palette.accent.withValues(alpha: 0.16),
          onDestinationSelected: (idx) =>
              ref.read(selectedTabProvider.notifier).state = idx,
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.library_books_outlined),
              selectedIcon: const Icon(Icons.library_books),
              label: labels[0],
            ),
            NavigationDestination(
              icon: const Icon(Icons.search_outlined),
              selectedIcon: const Icon(Icons.search),
              label: labels[1],
            ),
            NavigationDestination(
              icon: const Icon(Icons.menu_book_outlined),
              selectedIcon: const Icon(Icons.menu_book),
              label: labels[2],
            ),
            NavigationDestination(
              icon: const Icon(Icons.tune_outlined),
              selectedIcon: const Icon(Icons.tune),
              label: labels[3],
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryTab extends ConsumerWidget {
  const _LibraryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(sampleCatalogProvider);
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final palette = AppThemeEngine.paletteFor(themeMode);

    return ListView.separated(
      padding: const EdgeInsetsDirectional.all(16),
      itemCount: catalog.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final book = catalog[index];
        return Card(
          color: palette.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: palette.textSecondary.withValues(alpha: 0.18)),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              ref.read(selectedBookIndexProvider.notifier).state = index;
              ref.read(selectedTabProvider.notifier).state = 2; // Open Reader tab
            },
            child: Padding(
              padding: const EdgeInsetsDirectional.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bidiIsolate(book.title),
                    style: book.passage.language == 'ur'
                        ? AppThemeEngine.urduProseStyle(themeMode, fontSize: 19, height: 1.7)
                        : AppThemeEngine.arabicReadingStyle(
                            themeMode,
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                          ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    bidiIsolate(book.author),
                    style: AppThemeEngine.arabicUiStyle(
                      themeMode,
                      fontSize: 13,
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  PrintVerificationBadge(
                    attestation: book.passage.attestation,
                    themeMode: themeMode,
                    localeCode: localeCode,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SearchTab extends ConsumerStatefulWidget {
  const _SearchTab();

  @override
  ConsumerState<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends ConsumerState<_SearchTab> {
  final _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searchCtrl = ref.watch(searchControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final l10n = AppLocalizations(localeCode);
    final palette = AppThemeEngine.paletteFor(themeMode);

    return ListenableBuilder(
      listenable: searchCtrl,
      builder: (context, _) {
        return Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _textController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: localeCode == 'en' ? 'Search books…' : 'تلاش / بحث…',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.search),
                    constraints: const BoxConstraints(
                      minWidth: AppThemeTokens.minTouchTargetPx,
                      minHeight: AppThemeTokens.minTouchTargetPx,
                    ),
                    onPressed: () => searchCtrl.runSearch(_textController.text),
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onSubmitted: searchCtrl.runSearch,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Exact'),
                    selected: searchCtrl.mode == TantivySearchMode.exact,
                    onSelected: (_) => searchCtrl.setMode(TantivySearchMode.exact),
                  ),
                  ChoiceChip(
                    label: const Text('Broad'),
                    selected: searchCtrl.mode == TantivySearchMode.broad,
                    onSelected: (_) => searchCtrl.setMode(TantivySearchMode.broad),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                l10n.searchResultsCount(
                  searchCtrl.hits.length,
                  numeralStyle: numeralStyle,
                ),
                style: AppThemeEngine.arabicUiStyle(
                  themeMode,
                  fontSize: 13,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: searchCtrl.hits.length,
                  itemBuilder: (context, i) {
                    final hit = searchCtrl.hits[i];
                    return ListTile(
                      title: Text(
                        hit.bodyDisplay,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(bidiIsolate(hit.bookId)),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ReaderTab extends ConsumerWidget {
  const _ReaderTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(sampleCatalogProvider);
    final selectedIdx = ref.watch(selectedBookIndexProvider).clamp(0, catalog.length - 1);
    final book = catalog[selectedIdx];
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final hideHarakat = ref.watch(hideHarakatProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final pageSync = ref.watch(pageSyncProvider);

    return InteractiveReaderView(
      bookTitle: book.title,
      authorName: book.author,
      passage: book.passage,
      themeMode: themeMode,
      localizations: AppLocalizations(localeCode),
      pageSync: pageSync,
      hideHarakat: hideHarakat,
      numeralStyle: numeralStyle,
      annotations: AnnotationHooks(
        onToggleBookmark: (p) {
          final current = {...ref.read(bookmarkedIdsProvider)};
          if (!current.add(p.passageId)) current.remove(p.passageId);
          ref.read(bookmarkedIdsProvider.notifier).state = current;
        },
        onCopyCitation: (_, citation) {
          ref.read(lastCitationProvider.notifier).state = citation;
        },
      ),
    );
  }
}

class _NotesSettingsTab extends ConsumerWidget {
  const _NotesSettingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final hideHarakat = ref.watch(hideHarakatProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final bookmarks = ref.watch(bookmarkedIdsProvider);
    final lastCitation = ref.watch(lastCitationProvider);

    return ListView(
      padding: const EdgeInsetsDirectional.all(16),
      children: [
        const Text('Theme', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final mode in ReaderThemeMode.values)
              ChoiceChip(
                key: Key('theme_${mode.name}'),
                label: Text(mode.name.toUpperCase()),
                selected: themeMode == mode,
                onSelected: (_) => ref.read(themeModeProvider.notifier).state = mode,
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Language', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final code in ['ur', 'ar', 'en'])
              ChoiceChip(
                key: Key('locale_$code'),
                label: Text(code.toUpperCase()),
                selected: localeCode == code,
                onSelected: (_) => ref.read(localeCodeProvider.notifier).state = code,
              ),
          ],
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          title: const Text('Hide Harakat'),
          value: hideHarakat,
          onChanged: (v) => ref.read(hideHarakatProvider.notifier).state = v,
        ),
        SwitchListTile(
          title: const Text('Arabic-Indic Numerals (٠-٩)'),
          value: numeralStyle == CitationNumeralStyle.arabicIndic,
          onChanged: (v) => ref.read(numeralStyleProvider.notifier).state =
              v ? CitationNumeralStyle.arabicIndic : CitationNumeralStyle.western,
        ),
        const Divider(),
        Text('Bookmarks: ${bookmarks.length}'),
        if (lastCitation != null) ...[
          const SizedBox(height: 8),
          Text(lastCitation, textAlign: TextAlign.start),
        ],
      ],
    );
  }
}
