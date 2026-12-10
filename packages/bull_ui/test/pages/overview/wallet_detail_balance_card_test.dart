import 'dart:convert';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _background = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
  ),
);

void main() {
  Future<void> mount(WidgetTester tester, {required int balanceSat}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: WalletDetailBalanceCard.localBitcoin(
                background: _background,
                balanceText: WalletDetailBalanceAmount(balanceSat: balanceSat),
                fiatBalance: const Text('≈ 1,560.00 CAD'),
                eyeToggle: EyeToggle(
                  hideAmounts: false,
                  showLabel: 'Show amounts',
                  hideLabel: 'Hide amounts',
                  onChanged: (_) {},
                ),
                syncingIndicator: const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a seven-figure balance and its controls share the card', (
    tester,
  ) async {
    await mount(tester, balanceSat: 1248000);

    // The unit control next to a long balance used to take the whole width and
    // push the eye toggle out of the card; it now shrinks instead.
    expect(tester.takeException(), isNull);
    expect(find.text('1,248,000 sats'), findsOneWidget);
    final card = tester.getRect(find.byType(WalletDetailBalanceCard));
    final eye = tester.getRect(find.byTooltip('Hide amounts'));
    expect(eye.left, greaterThanOrEqualTo(card.left));
    expect(eye.right, lessThanOrEqualTo(card.right));
  });

  testWidgets('a short balance keeps its full size', (tester) async {
    await mount(tester, balanceSat: 21000);

    expect(tester.takeException(), isNull);
    expect(find.text('21,000 sats'), findsOneWidget);
    expect(
      tester.getRect(find.text('21,000 sats')).height,
      greaterThan(20),
      reason: 'Scaling down must not shrink a balance that already fits.',
    );
  });
}
