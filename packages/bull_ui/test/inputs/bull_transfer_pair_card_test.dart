import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {AppThemeType theme = AppThemeType.dark}) =>
    MaterialApp(
      theme: AppTheme.themeData(theme),
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: BullScaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(BullSpacing.page),
            child: child,
          ),
        ),
      ),
    );

void main() {
  testWidgets(
    'BullTransferPairCard renders both parties, badges, switch pill and meets tap-target guidelines',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        var fromTapped = false;
        var toTapped = false;
        var switched = false;

        await tester.pumpWidget(
          _app(
            BullTransferPairCard(
              from: BullTransferParty(
                directionLabel: 'From',
                name: 'Secure Bitcoin',
                balance: '49,999,984 sats',
                badge: BullWalletBadgeKind.bitcoin,
                onTap: () => fromTapped = true,
              ),
              to: BullTransferParty(
                directionLabel: 'To',
                name: 'Instant payments',
                balance: '949,262 sats',
                badge: BullWalletBadgeKind.liquid,
                onTap: () => toTapped = true,
              ),
              switchTooltip: 'Reverse direction',
              onSwitch: () => switched = true,
            ),
          ),
        );

        expect(find.text('FROM'), findsOneWidget);
        expect(find.text('TO'), findsOneWidget);
        expect(find.text('Secure Bitcoin'), findsOneWidget);
        expect(find.text('Instant payments'), findsOneWidget);
        expect(find.byType(BullFlipButton), findsOneWidget);
        expect(find.byType(BullWalletBadge), findsNWidgets(2));

        await tester.tap(find.byTooltip('Reverse direction'));
        expect(switched, isTrue);

        await tester.tap(find.text('Secure Bitcoin'));
        expect(fromTapped, isTrue);

        await tester.tap(find.text('Instant payments'));
        expect(toTapped, isTrue);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'BullTransferPairCard hides switch pill in single-row mode and loading state',
    (tester) async {
      await tester.pumpWidget(
        _app(
          const BullTransferPairCard(
            from: BullTransferParty(
              directionLabel: 'From',
              name: 'Secure Bitcoin',
              badge: BullWalletBadgeKind.bitcoin,
            ),
          ),
        ),
      );
      expect(find.byType(BullFlipButton), findsNothing);
      expect(find.text('TO'), findsNothing);

      await tester.pumpWidget(
        _app(
          BullTransferPairCard(
            loading: true,
            from: const BullTransferParty(directionLabel: 'From'),
            to: const BullTransferParty(directionLabel: 'To'),
            switchTooltip: 'Reverse direction',
            onSwitch: () {},
          ),
        ),
      );
      expect(find.byType(BullFlipButton), findsNothing);
      expect(find.text('Secure Bitcoin'), findsNothing);
    },
  );

  testWidgets(
    'BullTransferPairCard attaches cleanly above BullPaymentDestinationInput with inline TO label',
    (tester) async {
      await tester.pumpWidget(
        _app(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BullTransferPairCard(
                attachBottom: true,
                from: BullTransferParty(
                  directionLabel: 'From',
                  name: 'Secure Bitcoin',
                  balance: '49,999,984 sats',
                  badge: BullWalletBadgeKind.bitcoin,
                ),
              ),
              BullPaymentDestinationInput(
                value: '',
                inlineLabel: 'To',
                attachTop: true,
                hint: 'Enter external wallet address',
                pasteLabel: 'Paste',
                scanLabel: 'Scan',
                clearLabel: 'Clear',
                onChanged: (_) {},
                onPaste: () {},
                onScan: () {},
                onClear: () {},
              ),
            ],
          ),
        ),
      );

      expect(find.text('FROM'), findsOneWidget);
      expect(find.text('TO'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('FROM')).dx,
        equals(tester.getTopLeft(find.text('TO')).dx),
      );
    },
  );

  testWidgets(
    'BullTransferPairCard and attached input survive RTL and 2.0 text scaling without overflow',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates: bullUiLocalizationsDelegates,
          supportedLocales: BullUiLocalizations.supportedLocales,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: BullScaffold(
                body: Padding(
                  padding: const EdgeInsets.all(BullSpacing.page),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const BullTransferPairCard(
                        attachBottom: true,
                        from: BullTransferParty(
                          directionLabel: 'From',
                          name: 'Very long wallet name that must ellipsize',
                          balance: '49,999,984 sats',
                          badge: BullWalletBadgeKind.bitcoin,
                        ),
                      ),
                      BullPaymentDestinationInput(
                        value: '',
                        inlineLabel: 'To',
                        attachTop: true,
                        hint: 'Enter external wallet address',
                        pasteLabel: 'Paste',
                        scanLabel: 'Scan',
                        clearLabel: 'Clear',
                        onChanged: (_) {},
                        onPaste: () {},
                        onScan: () {},
                        onClear: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
