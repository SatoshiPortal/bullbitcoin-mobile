import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullSizes;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview_pages/overview_pages.dart' show HomeWarningCard;

const _warnings = [
  (
    'SOCKS5 proxy unavailable',
    'Bull could not connect to the configured SOCKS5 proxy.',
  ),
  (
    'Bitcoin and Liquid servers unavailable',
    'Tap to configure your server settings',
  ),
  ('Unable to connect to Boltz', 'Tap to configure'),
  (
    'Your wallets could not be loaded. Check your connection and try again.',
    'Pull down to refresh and try again',
  ),
  (
    'Your balances could not be updated and may be out of date.',
    'Pull down to refresh and try again',
  ),
  (
    'You cannot delete a wallet with ongoing swaps.',
    'Pull down to refresh and try again',
  ),
  (
    'The wallet you are trying to delete does not exist.',
    'Pull down to refresh and try again',
  ),
];

void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('every Home warning is exactly one Home card tall at $scale×', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(402 * 3, 874 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      for (final (title, description) in _warnings) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(402, 874),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: HomeWarningCard(
                      title: title,
                      description: description,
                      onTap: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(
          tester.getSize(find.byType(HomeWarningCard)).height,
          BullSizes.homeCard,
          reason: title,
        );
        expect(find.text(title), findsOneWidget);
        expect(find.text(description), findsOneWidget);
        expect(tester.takeException(), isNull, reason: title);
      }
    });
  }
}
