// Renders the Mirage storybook screens to PNG with real fonts. Skipped unless
// MIRAGE_SDK points at the Flutter SDK: see lib/mirage/README.md.
import 'dart:io';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullSwitch;
import 'package:bull_ui_catalogue/mirage/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _font(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

void main() {
  final sdk = Platform.environment['MIRAGE_SDK'] ?? '';
  // Pixel output depends on the host's text rasterization: render on demand,
  // never as part of the regular suite.
  final skip = sdk.isEmpty;

  setUpAll(() async {
    if (skip) return;
    await _font('Golos Text', 'assets/fonts/GolosText.ttf');
    await _font(
      'MaterialIcons',
      '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  });

  Future<void> boot(WidgetTester t, Store s, {bool dark = false}) async {
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      mirageApp(
        s,
        AppTheme.themeData(dark ? AppThemeType.dark : AppThemeType.light),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, String name) async {
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp).first,
      matchesGoldenFile('shots/$name.png'),
    );
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.ensureVisible(find.text(text).last);
    await t.pumpAndSettle();
    await t.tap(find.text(text).last);
    await t.pumpAndSettle();
  }

  Future<void> pin(WidgetTester t, String digits) async {
    for (final d in digits.split('')) {
      await t.tap(find.text(d).last);
      await t.pump();
    }
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String digits) async {
    await pin(t, digits);
    await tap(t, 'Continue');
    await pin(t, digits);
    await tap(t, 'Confirm');
  }

  Future<void> openMirage(WidgetTester t) async {
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await tap(t, 'Mirage');
  }

  testWidgets('A. one PIN, several views', skip: skip, (t) async {
    final s = Store.fresh();
    await boot(t, s);
    await shot(t, 'a1_home_no_views');
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await shot(t, 'a2_settings_mirage_entry');
    await tap(t, 'Mirage');
    await shot(t, 'a3_mirage_first_time');
    await tap(t, 'Coldcard Q');
    await tap(t, 'Savings');
    await shot(t, 'a4_mirage_selected');
    await tap(t, 'Create view');
    await t.enterText(find.byType(EditableText).first, 'Cold storage');
    await t.pumpAndSettle();
    await shot(t, 'a5_new_view_no_pin');
    await t.tap(find.byType(BullSwitch));
    await t.pumpAndSettle();
    await shot(t, 'a6_new_view_one_pin');
    await tap(t, 'Continue');
    await shot(t, 'a7_backup_check_scoped');
    await tap(t, 'Test backup');
    await tap(t, 'Continue');
    await shot(t, 'a8_choose_one_pin');
    await choose(t, '1111');
    await shot(t, 'a9_view_ready');
    await tap(t, 'Done');
    await shot(t, 'a10_home_switcher_one_pin');
  });

  testWidgets('B. a different PIN (decoy possible)', skip: skip, (t) async {
    final s = Store.protectedSingle();
    await boot(t, s);
    await pin(t, '1111');
    await tap(t, 'Unlock');
    await openMirage(t);
    await shot(t, 'b1_mirage_one_view_listed');
    await tap(t, 'Everyday');
    await tap(t, 'Create view');
    await t.enterText(find.byType(EditableText).first, 'Everyday');
    await t.pumpAndSettle();
    await shot(t, 'b2_new_view_inherits_pin');
    await tap(t, 'Use a different PIN');
    await shot(t, 'b3_new_view_different_pin');
    await tap(t, 'Continue');
    await shot(t, 'b4_choose_pin_new_view');
    await choose(t, '2222');
    await shot(t, 'b5_view_ready_own_pin');
  });

  testWidgets('C. decoy in use', skip: skip, (t) async {
    final s = Store.decoy();
    await boot(t, s);
    await pin(t, '9999');
    await tap(t, 'Unlock');
    await shot(t, 'c1_unlock_wrong_pin_no_count');
    await pin(t, '1111');
    await tap(t, 'Unlock');
    await shot(t, 'c2_home_1111_switcher');
    await t.tap(find.bySemanticsLabel('Switch view'));
    await t.pumpAndSettle();
    await shot(t, 'c3_switch_sheet');
    await tap(t, 'Cold storage');
    await openMirage(t);
    await shot(t, 'c4_mirage_views_1111');
    await tap(t, 'All wallets');
    await shot(t, 'c5_view_detail_shared');
  });

  testWidgets('D. decoy PIN looks like a one-view install', skip: skip, (
    t,
  ) async {
    final s = Store.decoy();
    await boot(t, s);
    await pin(t, '2222');
    await tap(t, 'Unlock');
    await shot(t, 'd1_home_2222');
    await openMirage(t);
    await shot(t, 'd2_mirage_2222');
    await tap(t, 'Everyday');
    await shot(t, 'd3_view_detail_alone');
  });

  testWidgets('E. dark', skip: skip, (t) async {
    final s = Store.protectedSingle();
    await boot(t, s, dark: true);
    await pin(t, '1111');
    await tap(t, 'Unlock');
    await openMirage(t);
    await tap(t, 'Coldcard Q');
    await tap(t, 'Create view');
    await t.enterText(find.byType(EditableText).first, 'Cold storage');
    await t.pumpAndSettle();
    await tap(t, 'Use a different PIN');
    await shot(t, 'e1_dark_new_view_different_pin');
  });
}
