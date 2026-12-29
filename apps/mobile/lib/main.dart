import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_database_provider.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';
import 'package:maktabatul_kabeer/features/account/account_sync_panel.dart';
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
    final l10n = AppLocalizations(localeCode);

    return MaterialApp(
      title: l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppThemeEngine.buildTheme(themeMode, localeCode: localeCode),
      builder: (context, child) => Directionality(
        textDirection: l10n.textDirection,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const MainShellScreen(),
    );
  }
}

class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen>
    with WidgetsBindingObserver {
  bool _restoreScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _saveSession();
    }
  }

  void _restoreSession(LocalUserDatabase database) {
    final session = database.getAutosaveReadingSession();
    if (session == null) return;
    try {
      final tabs = jsonDecode(session.tabsJson) as List<dynamic>;
      if (tabs.isEmpty || session.activeTabIndex >= tabs.length) return;
      final activeTab = tabs[session.activeTabIndex] as Map<String, dynamic>;
      final bookId = activeTab['book_id'] as String?;
      if (bookId == null) return;
      final catalog = ref.read(sampleCatalogProvider);
      final bookIndex = catalog.indexWhere((book) => book.bookId == bookId);
      if (bookIndex < 0) return;

      ref.read(selectedBookIndexProvider.notifier).state = bookIndex;
      ref
          .read(readerContentModeProvider.notifier)
          .state = activeTab['mode'] == 'pdf'
          ? ReaderContentMode.pdf
          : ReaderContentMode.unicode;
      ref.read(selectedTabProvider.notifier).state = 2;
    } on Object {
      // Ignore an obsolete or malformed autosave and keep the library usable.
    }
  }

  Future<void> _saveSession({int? bookIndex}) async {
    final catalog = ref.read(sampleCatalogProvider);
    final index = bookIndex ?? ref.read(selectedBookIndexProvider) ?? 0;
    if (index < 0 || index >= catalog.length) return;
    final book = catalog[index];
    final l10n = AppLocalizations(ref.read(localeCodeProvider));
    try {
      final database = await ref.read(localUserDatabaseProvider.future);
      final progress = database.getReadingProgress(
        book.bookId,
        editionId: book.passage.editionId,
      );
      final mode =
          progress?.activeMode ?? ref.read(readerContentModeProvider).name;
      database.upsertReadingSession(
        ReadingSessionRow(
          id: 'mobile-autosave',
          name: l10n.autosaveSessionName,
          tabsJson: jsonEncode([
            {
              'book_id': book.bookId,
              'edition_id': book.passage.editionId,
              'passage_id': book.passage.passageId,
              'volume': book.passage.volumeNo ?? 1,
              'page': book.passage.printedPageNo ?? book.passage.pdfPageNo ?? 1,
              'mode': mode,
              'scroll_ratio': progress?.scrollRatio ?? 0.0,
            },
          ]),
          activeTabIndex: 0,
          isAutosave: true,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } on Object {
      // A lifecycle callback must not crash the app if storage is unavailable.
    }
  }

  @override
  Widget build(BuildContext context) {
    final tabIndex = ref.watch(selectedTabProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final l10n = AppLocalizations(localeCode);
    final palette = AppThemeEngine.paletteFor(themeMode);
    final databaseState = ref.watch(localUserDatabaseProvider);

    final database = databaseState.valueOrNull;
    if (database == null) {
      return Directionality(
        textDirection: l10n.textDirection,
        child: Scaffold(
          backgroundColor: palette.background,
          body: Center(
            child: databaseState.hasError
                ? Text(l10n.storageFailedMessage)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(l10n.storageLoadingMessage),
                    ],
                  ),
          ),
        ),
      );
    }

    if (!_restoreScheduled) {
      _restoreScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restoreSession(database);
      });
    }
    ref.listen<int>(selectedBookIndexProvider, (previous, next) {
      if (previous != null && previous != next) {
        _saveSession(bookIndex: next);
      }
    });

    final pages = [
      const _LibraryTab(),
      const _SearchTab(),
      _ReaderTab(database: database),
      _NotesSettingsTab(database: database),
    ];

    final labels = [
      l10n.libraryLabel,
      l10n.searchLabel,
      l10n.readerLabel,
      l10n.notesSettingsLabel,
    ];

    return Directionality(
      textDirection: l10n.textDirection,
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: IndexedStack(index: tabIndex, children: pages),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tabIndex,
          backgroundColor: palette.surface,
          indicatorColor: palette.accent.withValues(alpha: 0.16),
          onDestinationSelected: (idx) {
            ref.read(selectedTabProvider.notifier).state = idx;
            if (idx == 2) _saveSession();
          },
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
            side: BorderSide(
              color: palette.textSecondary.withValues(alpha: 0.18),
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              ref.read(selectedBookIndexProvider.notifier).state = index;
              ref.read(selectedTabProvider.notifier).state =
                  2; // Open Reader tab
            },
            child: Padding(
              padding: const EdgeInsetsDirectional.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bidiIsolate(book.title),
                    style: book.passage.language == 'ur'
                        ? AppThemeEngine.urduProseStyle(
                            themeMode,
                            fontSize: 19,
                            height: 1.7,
                          )
                        : AppThemeEngine.arabicReadingStyle(
                            themeMode,
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                          ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    bidiIsolate(book.author),
                    style: AppThemeEngine.uiStyleFor(
                      themeMode,
                      localeCode: book.passage.language,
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
    final catalog = ref.watch(sampleCatalogProvider);
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final l10n = AppLocalizations(localeCode);
    final palette = AppThemeEngine.paletteFor(themeMode);

    String bookTitle(String bookId) {
      final matches = catalog.where((book) => book.bookId == bookId);
      return matches.isEmpty ? l10n.unknownBookLabel : matches.first.title;
    }

    return ListenableBuilder(
      listenable: searchCtrl,
      builder: (context, _) {
        final hasEmptySearchResult =
            _textController.text.trim().isNotEmpty &&
            searchCtrl.hits.isEmpty &&
            !searchCtrl.isLoading &&
            searchCtrl.error == null;

        return Padding(
          padding: const EdgeInsetsDirectional.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _textController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l10n.searchHint,
                  suffixIcon: IconButton(
                    tooltip: l10n.searchLabel,
                    icon: const Icon(Icons.search),
                    constraints: const BoxConstraints(
                      minWidth: AppThemeTokens.minTouchTargetPx,
                      minHeight: AppThemeTokens.minTouchTargetPx,
                    ),
                    onPressed: () => searchCtrl.runSearch(_textController.text),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onSubmitted: searchCtrl.runSearch,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(l10n.exactSearchLabel),
                    selected: searchCtrl.mode == TantivySearchMode.exact,
                    onSelected: (_) =>
                        searchCtrl.setMode(TantivySearchMode.exact),
                  ),
                  ChoiceChip(
                    label: Text(l10n.broadSearchLabel),
                    selected: searchCtrl.mode == TantivySearchMode.broad,
                    onSelected: (_) =>
                        searchCtrl.setMode(TantivySearchMode.broad),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                l10n.searchResultsCount(
                  searchCtrl.hits.length,
                  numeralStyle: numeralStyle,
                ),
                style: AppThemeEngine.uiStyleFor(
                  themeMode,
                  localeCode: localeCode,
                  fontSize: 13,
                  color: palette.textSecondary,
                ),
              ),
              if (searchCtrl.error != null) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.searchFailedMessage,
                  style: AppThemeEngine.uiStyleFor(
                    themeMode,
                    localeCode: localeCode,
                    fontSize: 13,
                    color: palette.textSecondary,
                  ),
                ),
              ],
              if (hasEmptySearchResult) ...[
                const SizedBox(height: 6),
                Text(
                  l10n.noMatchingBooksMessage,
                  style: AppThemeEngine.uiStyleFor(
                    themeMode,
                    localeCode: localeCode,
                    fontSize: 13,
                    color: palette.textSecondary,
                  ),
                ),
              ],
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
                      subtitle: Text(bidiIsolate(bookTitle(hit.bookId))),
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
  const _ReaderTab({required this.database});

  final LocalUserDatabase database;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(localDataRevisionProvider);
    final catalog = ref.watch(sampleCatalogProvider);
    final selectedIdx = ref
        .watch(selectedBookIndexProvider)
        .clamp(0, catalog.length - 1);
    final book = catalog[selectedIdx];
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final l10n = AppLocalizations(localeCode);
    final hideHarakat = ref.watch(hideHarakatProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final pageSync = ref.watch(pageSyncProvider);
    final readerMode = ref.watch(readerContentModeProvider);
    final bookmarkId =
        'bookmark:${book.bookId}:${book.passage.editionId}:${book.passage.passageId}';
    final isBookmarked = database
        .listBookmarks(bookId: book.bookId)
        .any((bookmark) => bookmark.id == bookmarkId);

    void showStatus(String message) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }

    return InteractiveReaderView(
      bookTitle: book.title,
      authorName: book.author,
      passage: book.passage,
      themeMode: themeMode,
      localizations: l10n,
      pageSync: pageSync,
      initialMode: readerMode,
      isBookmarked: isBookmarked,
      hideHarakat: hideHarakat,
      numeralStyle: numeralStyle,
      annotations: AnnotationHooks(
        onToggleBookmark: (p) {
          final id = 'bookmark:${p.bookId}:${p.editionId}:${p.passageId}';
          final exists = database
              .listBookmarks(bookId: p.bookId)
              .any((bookmark) => bookmark.id == id);
          if (exists) {
            database.removeBookmark(id);
          } else {
            database.addBookmark(
              BookmarkRow(
                id: id,
                bookId: p.bookId,
                editionId: p.editionId,
                passageId: p.passageId,
                volume: p.volumeNo ?? 1,
                page: p.printedPageNo ?? p.pdfPageNo ?? 1,
                pdfPageNo: p.pdfPageNo,
              ),
            );
          }
          ref.read(localDataRevisionProvider.notifier).state++;
        },
        onAddHighlight: (p, scalarStart, scalarEnd, color) {
          database.upsertHighlight(
            HighlightRow(
              id: 'highlight:${p.bookId}:${p.passageId}:${DateTime.now().microsecondsSinceEpoch}',
              bookId: p.bookId,
              editionId: p.editionId,
              anchorType: 'unicode',
              passageId: p.passageId,
              charStart: scalarStart,
              charEnd: scalarEnd,
              color: color,
              updatedAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );
          ref.read(localDataRevisionProvider.notifier).state++;
          showStatus(l10n.highlightSavedMessage);
        },
        onAddNote: (p, bodyMarkdown) {
          database.upsertNote(
            NoteRow(
              id: 'note:${p.bookId}:${DateTime.now().microsecondsSinceEpoch}',
              bookId: p.bookId,
              editionId: p.editionId,
              passageId: p.passageId,
              bodyMarkdown: bodyMarkdown,
              updatedAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );
          ref.read(localDataRevisionProvider.notifier).state++;
          showStatus(l10n.noteSavedMessage);
        },
        onProgressChanged: (p, mode, scrollRatio) {
          ref.read(readerContentModeProvider.notifier).state = mode;
          database.upsertReadingProgress(
            ReadingProgressRow(
              bookId: p.bookId,
              editionId: p.editionId,
              passageId: mode == ReaderContentMode.unicode ? p.passageId : null,
              pdfPageNo: mode == ReaderContentMode.pdf ? p.pdfPageNo : null,
              activeMode: mode.name,
              scrollRatio: scrollRatio,
              deviceId: database.getOrCreateDeviceId(),
              updatedAt: DateTime.now().toUtc().toIso8601String(),
            ),
          );
        },
        onCopyCitation: (_, citation) {
          Clipboard.setData(ClipboardData(text: citation));
          ref.read(lastCitationProvider.notifier).state = citation;
          showStatus(l10n.citationCopiedMessage);
        },
      ),
    );
  }
}

class _NotesSettingsTab extends ConsumerWidget {
  const _NotesSettingsTab({required this.database});

  final LocalUserDatabase database;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(localDataRevisionProvider);
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final l10n = AppLocalizations(localeCode);
    final hideHarakat = ref.watch(hideHarakatProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final bookmarks = database.listBookmarks();
    final notes = database.listNotes();
    final highlights = database.listHighlights();
    final session = database.getAutosaveReadingSession();
    final catalog = ref.watch(sampleCatalogProvider);
    final lastCitation = ref.watch(lastCitationProvider);

    String bookTitle(String bookId) {
      final matches = catalog.where((book) => book.bookId == bookId);
      return matches.isEmpty ? l10n.unknownBookLabel : matches.first.title;
    }

    String highlightExcerpt(HighlightRow highlight) {
      if (highlight.anchorType == 'unicode' &&
          highlight.charStart != null &&
          highlight.charEnd != null) {
        final matches = catalog.where(
          (book) =>
              book.bookId == highlight.bookId &&
              book.passage.passageId == highlight.passageId,
        );
        if (matches.isNotEmpty) {
          final runes = matches.first.passage.bodyDisplay.runes.toList();
          final start = highlight.charStart!.clamp(0, runes.length);
          final end = highlight.charEnd!.clamp(start, runes.length);
          if (end > start) {
            return String.fromCharCodes(runes.sublist(start, end));
          }
        }
      }
      if (highlight.pdfPageNo != null) {
        return l10n.pdfPageLabel(
          highlight.pdfPageNo!,
          numeralStyle: numeralStyle,
        );
      }
      return l10n.highlightFallbackLabel;
    }

    Map<String, dynamic>? activeSessionTab;
    if (session != null) {
      try {
        final tabs = jsonDecode(session.tabsJson) as List<dynamic>;
        if (tabs.isNotEmpty && session.activeTabIndex < tabs.length) {
          activeSessionTab =
              tabs[session.activeTabIndex] as Map<String, dynamic>;
        }
      } on Object {
        activeSessionTab = null;
      }
    }

    return ListView(
      padding: const EdgeInsetsDirectional.all(16),
      children: [
        Text(
          l10n.themeLabel,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final mode in ReaderThemeMode.values)
              ChoiceChip(
                key: Key('theme_${mode.name}'),
                label: Text(l10n.themeName(mode)),
                selected: themeMode == mode,
                onSelected: (_) =>
                    ref.read(themeModeProvider.notifier).state = mode,
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          l10n.languageLabel,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final code in ['ur', 'ar', 'en'])
              ChoiceChip(
                key: Key('locale_$code'),
                label: Text(l10n.languageName(code)),
                selected: localeCode == code,
                onSelected: (_) =>
                    ref.read(localeCodeProvider.notifier).state = code,
              ),
          ],
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          title: Text(l10n.hideHarakatLabel),
          value: hideHarakat,
          onChanged: (v) => ref.read(hideHarakatProvider.notifier).state = v,
        ),
        SwitchListTile(
          title: Text(l10n.arabicIndicNumeralsLabel),
          value: numeralStyle == CitationNumeralStyle.arabicIndic,
          onChanged: (v) => ref.read(numeralStyleProvider.notifier).state = v
              ? CitationNumeralStyle.arabicIndic
              : CitationNumeralStyle.western,
        ),
        const Divider(),
        Text(
          l10n.savedItemsTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(l10n.bookmarksCount(bookmarks.length, numeralStyle: numeralStyle)),
        if (bookmarks.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6),
            child: Text(l10n.emptyBookmarksMessage),
          )
        else
          for (final bookmark in bookmarks)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(bookTitle(bookmark.bookId)),
              subtitle: Text(
                l10n.volumePageLabel(
                  bookmark.volume,
                  bookmark.page,
                  numeralStyle: numeralStyle,
                ),
              ),
              trailing: IconButton(
                tooltip: l10n.deleteLabel,
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  database.removeBookmark(bookmark.id);
                  ref.read(localDataRevisionProvider.notifier).state++;
                },
              ),
              onTap: () {
                final index = catalog.indexWhere(
                  (book) => book.bookId == bookmark.bookId,
                );
                if (index >= 0) {
                  ref.read(selectedBookIndexProvider.notifier).state = index;
                  ref.read(selectedTabProvider.notifier).state = 2;
                }
              },
            ),
        const Divider(),
        Text(
          l10n.notesTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (notes.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6),
            child: Text(l10n.emptyNotesMessage),
          )
        else
          for (final note in notes)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(bookTitle(note.bookId)),
              subtitle: Text(
                note.bodyMarkdown,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: l10n.deleteLabel,
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  database.removeNote(note.id);
                  ref.read(localDataRevisionProvider.notifier).state++;
                },
              ),
              onTap: () {
                final index = catalog.indexWhere(
                  (book) => book.bookId == note.bookId,
                );
                if (index >= 0) {
                  ref.read(selectedBookIndexProvider.notifier).state = index;
                  ref.read(selectedTabProvider.notifier).state = 2;
                }
              },
            ),
        const Divider(),
        Text(
          l10n.highlightsTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (highlights.isEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6),
            child: Text(l10n.emptyHighlightsMessage),
          )
        else
          for (final highlight in highlights)
            ListTile(
              key: Key('highlight_tile_${highlight.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(bookTitle(highlight.bookId)),
              subtitle: Text(
                highlightExcerpt(highlight),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                key: Key('delete_highlight_${highlight.id}'),
                tooltip: l10n.deleteLabel,
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  database.removeHighlight(highlight.id);
                  ref.read(localDataRevisionProvider.notifier).state++;
                },
              ),
              onTap: () {
                final index = catalog.indexWhere(
                  (book) => book.bookId == highlight.bookId,
                );
                if (index >= 0) {
                  ref.read(selectedBookIndexProvider.notifier).state = index;
                  ref.read(selectedTabProvider.notifier).state = 2;
                }
              },
            ),
        const Divider(),
        Text(
          l10n.recentReadingTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (activeSessionTab == null)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 6),
            child: Text(l10n.emptyReadingMessage),
          )
        else
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(bookTitle(activeSessionTab['book_id'] as String)),
            subtitle: Text(
              session!.isAutosave ? l10n.autosaveSessionName : session.name,
            ),
            trailing: TextButton(
              onPressed: () {
                final bookId = activeSessionTab!['book_id'] as String;
                final index = catalog.indexWhere(
                  (book) => book.bookId == bookId,
                );
                if (index >= 0) {
                  ref.read(selectedBookIndexProvider.notifier).state = index;
                  ref
                      .read(readerContentModeProvider.notifier)
                      .state = activeSessionTab['mode'] == 'pdf'
                      ? ReaderContentMode.pdf
                      : ReaderContentMode.unicode;
                  ref.read(selectedTabProvider.notifier).state = 2;
                }
              },
              child: Text(l10n.resumeReadingLabel),
            ),
          ),
        const Divider(),
        if (lastCitation != null) ...[
          Text(
            l10n.lastCitationTitle,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(lastCitation, textAlign: TextAlign.start),
          const Divider(),
        ],
        AccountSyncPanel(database: database),
      ],
    );
  }
}
