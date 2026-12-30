import 'dart:io';
import 'dart:typed_data';

import 'package:bull_ui/bull_ui.dart' show BullSizes;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart' show FontLoader;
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

Future<double> _pump(
  WidgetTester tester, {
  required String title,
  required String description,
  required double width,
  required double scale,
}) async {
  tester.view.physicalSize = Size(width * 3, 874 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: testBullThemeData(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 874),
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
  expect(tester.takeException(), isNull, reason: title);
  expect(find.text(title), findsOneWidget);
  expect(find.text(description), findsOneWidget);
  expect(
    find.descendant(
      of: find.byType(HomeWarningCard),
      matching: find.byType(FittedBox),
    ),
    findsNothing,
  );
  return tester.getSize(find.byType(HomeWarningCard)).height;
}

void main() {
  setUpAll(() async {
    final font = await File('../../../assets/fonts/GolosText.ttf')
        .readAsBytes();
    await (FontLoader(
      'Golos Text',
    )..addFont(Future.value(ByteData.sublistView(font)))).load();
  });

  testWidgets('every English Home warning is one Home card tall at 1.0×', (
    tester,
  ) async {
    for (final (title, description) in _warnings) {
      final height = await _pump(
        tester,
        title: title,
        description: description,
        width: 402,
        scale: 1,
      );
      expect(height, BullSizes.homeCard, reason: title);
    }
  });

  testWidgets('the longest shipped translation grows the card', (tester) async {
    const title =
        'Deine Wallets konnten nicht geladen werden. Prüfe deine Verbindung '
        'und versuche es erneut.';
    const description =
        'Zum Aktualisieren nach unten ziehen und erneut versuchen';
    final height = await _pump(
      tester,
      title: title,
      description: description,
      width: 360,
      scale: 1,
    );
    expect(height, greaterThan(BullSizes.homeCard));
  });

  for (final (width, scale) in [(402.0, 1.3), (402.0, 2.0), (360.0, 1.0)]) {
    testWidgets('warnings grow instead of shrinking text at ${width}pt, '
        '$scale×', (tester) async {
      for (final (title, description) in _warnings) {
        final height = await _pump(
          tester,
          title: title,
          description: description,
          width: width,
          scale: scale,
        );
        expect(height, greaterThanOrEqualTo(BullSizes.homeCard));
        final titleSize = tester.getSize(find.text(title));
        final style = tester.widget<Text>(find.text(title)).style!;
        expect(
          titleSize.height,
          greaterThanOrEqualTo(style.fontSize! * scale),
          reason: title,
        );
      }
    });
  }
}
