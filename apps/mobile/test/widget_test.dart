import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/main.dart';

void main() {
  testWidgets('Track C 4-tab RTL shell navigates Library -> Search -> Reader -> Settings',
      (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MaktabatulKabeerApp()));
    await tester.pumpAndSettle();

    // Library tab shows books and strictly suppresses unverified موافق للمطبوع
    expect(find.textContaining('صحيح البخاري'), findsOneWidget);
    expect(find.textContaining('موافق للمطبوع'), findsNothing);
    expect(AppThemeTokens.urduFontFamily, 'Mehr Nastaliq Web');

    // Switch to Search tab
    await tester.tap(find.byIcon(Icons.search_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'البخاري');
    await tester.tap(
      find.descendant(of: find.byType(TextField), matching: find.byIcon(Icons.search)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('نتیجہ'), findsOneWidget);

    // Switch to Reader tab
    await tester.tap(find.byIcon(Icons.menu_book_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('footnotes_panel')), findsOneWidget);

    // Switch to Notes / Settings tab and toggle AMOLED theme & English locale
    await tester.tap(find.byIcon(Icons.tune_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('theme_amoled')));
    await tester.tap(find.byKey(const Key('locale_en')));
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsOneWidget);
  });
}
