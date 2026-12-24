import 'dart:io';

import 'package:atlas/frames/pages/tools_bip85_frame.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bip85_pages/bip85_pages.dart' show Bip85Page;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_paths.dart';
import 'tools_locale_harness.dart';

/// Extended keys and long hexadecimal entropy.
final _secretLike = RegExp(r'(?:[xyztuv]p(?:rv|ub)|\b[0-9a-fA-F]{32,}\b)');

void main() {
  loadToolsFont();

  eachToolsLocale('renders the BIP85 page from the catalogue', (
    tester,
    locale,
    theme,
  ) async {
    final loc = await pumpToolsFrame(
      tester,
      'tools-bip85',
      ToolsBip85Frame.new,
      locale: locale,
      theme: theme,
    );
    expect(find.text(loc.bip85ExperimentalWarning), findsOneWidget);
    expect(find.bySemanticsLabel(loc.bip85NextMnemonic), findsOneWidget);
    expect(find.bySemanticsLabel(loc.bip85NextHex), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the BIP85 frame holds no entropy, mnemonic or extended key', (
    tester,
  ) async {
    await pumpToolsFrame(
      tester,
      'tools-bip85',
      ToolsBip85Frame.new,
      locale: const Locale('en'),
      theme: AppThemeType.light,
    );
    final page = tester.widget<Bip85Page>(find.byType(Bip85Page));
    expect(page.derivationCount, 0);
    expect(
      () => page.derivationBuilder(tester.element(find.byType(Bip85Page)), 0),
      throwsStateError,
    );
    expect(find.byType(EditableText), findsNothing);
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final value = text.data ?? text.textSpan?.toPlainText() ?? '';
      expect(_secretLike.hasMatch(value), isFalse, reason: value);
    }
  });

  test('the BIP85 fixtures and frame hold no key material', () {
    final root = p.join(atlasRepositoryRoot, 'packages/atlas/lib/frames');
    for (final path in [
      p.join(root, 'tools_fixtures.dart'),
      p.join(root, 'pages/tools_bip85_frame.dart'),
    ]) {
      final source = File(path).readAsStringSync();
      expect(_secretLike.hasMatch(source), isFalse, reason: path);
      expect(
        RegExp(r"'(?:[a-z]{3,8} ){11,}[a-z]{3,8}'").hasMatch(source),
        isFalse,
        reason: '$path holds a twelve-word phrase',
      );
    }
  });
}
