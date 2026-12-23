import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:maktabatul_kabeer/core/search/frb_search_engine_bridge.dart';
import 'package:maktabatul_kabeer/core/search/search_engine_bridge.dart';
import 'package:maktabatul_kabeer/src/rust/api.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('generated FRB bindings initialize and call native search', (
    tester,
  ) async {
    final supportDirectory = Directory.systemTemp;
    final indexRoot = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}frb-integration-test',
    );
    final bridge = FrbSearchEngineBridge();

    await bridge.initEngines(
      passageIndexDir: '${indexRoot.path}${Platform.pathSeparator}passages',
      dictionaryIndexDir:
          '${indexRoot.path}${Platform.pathSeparator}dictionary',
    );

    expect(
      await bridge.searchPassages(const SearchQuery(query: 'مستند آزمائش')),
      isEmpty,
    );
    expect((await evaluateMorphology(word: 'الكتاب')).surface, 'الكتاب');
  });
}
