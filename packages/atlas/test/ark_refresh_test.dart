import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkAccountData, ArkAccountPage, ArkFallbackDelegate, ArkReviewAmount;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountHero,
        BullSpacing,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'ark_frame_checks.dart';
import 'refresh_frame_checks.dart';

void main() {
  testWidgets('Ark account without a snapshot uses plain feedback', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: refreshFrameTheme(),
        localizationsDelegates: const [
          ArkFallbackDelegate(),
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: ArkAccountPage(
          data: const ArkAccountData(
            enabled: true,
            hasSnapshot: false,
            loading: false,
            sats: null,
            hidden: false,
            qualifier: null,
            attention: null,
          ),
          activity: null,
          fiat: null,
          onBack: () {},
          onSend: () {},
          onReceive: () {},
          onVtxos: () {},
          onSettings: () {},
          onRefresh: simulateAtlasRefresh,
          onRetry: () {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey('ark-wallet-balance')), findsNothing);
    await expectFrameRefresh(
      tester,
      first: find.text('Ark is unavailable. Try again.'),
      refreshLine: false,
    );
  });

  testWidgets('Ark account holds the pattern still during refresh', (
    tester,
  ) async {
    await mountRefreshFrame(tester, 'ark-account');
    final hero = find.byKey(const ValueKey('ark-wallet-balance'));
    await expectFrameRefresh(
      tester,
      first: find.text('TODAY'),
      slow: hero,
      stationary: find
          .descendant(of: hero, matching: find.byType(DecoratedBox))
          .first,
      refreshLine: false,
    );
  });

  testWidgets('Ark exits pull plain on the list and parallax on the card', (
    tester,
  ) async {
    await mountArkVariant(tester, 'ark-exits');
    final row = find.text('25,000 SATS', findRichText: true);
    await expectFrameRefresh(
      tester,
      first: find.text('FOR EMERGENCY USE ONLY'),
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(ArkReviewAmount), findsNothing);
    final detailsAmount = find.byType(BullAmountHero);
    expect(detailsAmount, findsOneWidget);
    final padding = find.ancestor(
      of: detailsAmount,
      matching: find.byType(Padding),
    );
    expect(
      tester.widgetList<Padding>(padding).map((widget) => widget.padding),
      contains(const EdgeInsets.only(bottom: BullSpacing.lg)),
    );
    await expectFrameRefresh(
      tester,
      first: find.text('Exit started'),
      slow: detailsAmount,
    );
  });
}
