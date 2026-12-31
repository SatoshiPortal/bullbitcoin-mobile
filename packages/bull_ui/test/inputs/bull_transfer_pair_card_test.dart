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
        for (final (caption, wallet, amount, badgeIndex) in [
          ('FROM', 'Secure Bitcoin', '49,999,984 sats', 0),
          ('TO', 'Instant payments', '949,262 sats', 1),
        ]) {
          final label = tester.getRect(find.text(caption));
          final value = tester.getRect(find.text(wallet));
          final balance = tester.getRect(find.text(amount));
          final badge = tester.getRect(
            find.byType(BullWalletBadge).at(badgeIndex),
          );
          expect(label.bottom, lessThan(value.top));
          expect(label.left, badge.left);
          expect(badge.right, lessThan(value.left));
          expect(value.bottom, lessThanOrEqualTo(balance.top));
          expect(
            balance.left,
            value.left,
            reason: 'the balance lines up with the name, not with the badge',
          );
        }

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

  testWidgets('a balance without a badge starts at the label edge', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const BullTransferPairCard(
          from: BullTransferParty(
            directionLabel: 'From',
            name: 'Secure Bitcoin',
            balance: '340,000 sats',
          ),
        ),
      ),
    );

    final label = tester.getRect(find.text('FROM'));
    expect(tester.getRect(find.text('Secure Bitcoin')).left, label.left);
    expect(tester.getRect(find.text('340,000 sats')).left, label.left);
  });

  for (final (value, recognised, error) in [
    ('', false, null),
    ('invalid address', false, 'Invalid destination'),
    (
      'lq1qfixtureaddress0123456789abcdefghijklmnopqrstuvwxyz0123456789',
      true,
      null,
    ),
  ]) {
    testWidgets(
      'attached TO stacks its label above the value (empty: ${value.isEmpty}, recognised: $recognised)',
      (tester) async {
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = const Size(780, 1688);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        const fromFrame = ValueKey('transfer-frame');
        const toFrame = ValueKey('to-frame');
        await tester.pumpWidget(
          _app(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BullTransferPairCard(
                  key: fromFrame,
                  attachedDestination: BullPaymentDestinationInput(
                    key: toFrame,
                    value: value,
                    label: 'To',
                    attachTop: true,
                    recognised: recognised,
                    error: error,
                    hint: 'Enter external wallet address',
                    clearLabel: 'Clear',
                    scanLabel: 'Scan',
                    onChanged: (_) {},
                    onScan: () {},
                  ),
                  from: BullTransferParty(
                    directionLabel: 'From',
                    name: 'Secure Bitcoin',
                    balance: '49,999,984 sats',
                    badge: BullWalletBadgeKind.bitcoin,
                    onTap: () {},
                  ),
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
        final scan = find.byTooltip('Scan');
        final fromTop = tester.getTopLeft(find.byKey(fromFrame)).dy;
        final toTop = tester.getTopLeft(find.byKey(toFrame)).dy;
        final rowHeight = toTop - fromTop;
        expect(rowHeight, greaterThanOrEqualTo(BullSizes.input));
        final toHeight = recognised
            ? tester.getSize(find.byKey(toFrame)).height
            : InputDecorator.containerOf(
                tester.element(find.byType(EditableText)),
              )?.size.height;
        expect(toHeight, rowHeight);
        final fromLabel = tester.getRect(find.text('FROM'));
        final toLabel = tester.getRect(find.text('TO'));
        expect(fromLabel.top, greaterThan(fromTop));
        expect(
          fromLabel.bottom,
          lessThan(tester.getTopLeft(find.text('Secure Bitcoin')).dy),
        );
        expect(toLabel.top, greaterThan(toTop));
        final body = recognised
            ? find.descendant(
                of: find.byType(BullTextLink),
                matching: find.byType(Text),
              )
            : value.isEmpty
            ? find.text('Enter external wallet address')
            : find.byType(EditableText);
        expect(tester.getTopLeft(body).dx, fromLabel.left);
        final badge = tester.getRect(find.byType(BullWalletBadge));
        expect(badge.left, fromLabel.left);
        expect(
          badge.right,
          lessThan(tester.getTopLeft(find.text('Secure Bitcoin')).dx),
        );
        expect(toLabel.left, tester.getTopLeft(body).dx);
        expect(toLabel.bottom, lessThan(tester.getTopLeft(body).dy));
        expect(
          tester.getTopLeft(scan).dx - tester.getTopRight(body).dx,
          greaterThanOrEqualTo(BullSpacing.md - 0.1),
        );
        expect(tester.getSize(scan), const Size.square(48));
        expect(
          tester.getCenter(scan).dx,
          tester.getCenter(find.byIcon(BullIcons.expandMore)).dx,
        );
      },
    );
  }

  for (final scale in [1.3, 2.0]) {
    testWidgets(
      'attached outer surfaces remain equal in RTL at text scale $scale',
      (tester) async {
        const groupKey = ValueKey('transfer-group');
        const editorKey = ValueKey('transfer-editor');
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.dark),
            localizationsDelegates: bullUiLocalizationsDelegates,
            supportedLocales: BullUiLocalizations.supportedLocales,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: MediaQueryData(
                  size: const Size(320, 640),
                  textScaler: TextScaler.linear(scale),
                ),
                child: BullScaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(BullSpacing.page),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        BullTransferPairCard(
                          key: groupKey,
                          errorText: 'Choose a wallet',
                          from: const BullTransferParty(
                            directionLabel: 'From',
                            name: 'Very long wallet name that must ellipsize',
                            balance: '49,999,984 sats',
                            badge: BullWalletBadgeKind.bitcoin,
                          ),
                          attachedDestination: BullPaymentDestinationInput(
                            key: editorKey,
                            value: '',
                            label: 'To',
                            attachTop: true,
                            hint: 'Enter external wallet address',
                            scanLabel: 'Scan',
                            onChanged: (_) {},
                            onScan: () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final editor = find.byType(EditableText);
        final surface = InputDecorator.containerOf(tester.element(editor));
        if (surface == null) throw StateError('Expected destination surface');
        final to = surface.localToGlobal(Offset.zero) & surface.size;
        final fromHeight = to.top - tester.getTopLeft(find.byKey(groupKey)).dy;
        expect(fromHeight, greaterThanOrEqualTo(64));
        expect(to.height, closeTo(fromHeight, 0.1));
        expect(
          tester.getTopLeft(find.text('Choose a wallet')).dy,
          greaterThanOrEqualTo(to.bottom),
        );
        final outline = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byKey(groupKey),
                matching: find.byType(DecoratedBox),
              ),
            )
            .singleWhere(
              (box) => box.position == DecorationPosition.foreground,
            );
        expect(
          (outline.decoration as BoxDecoration).border,
          Border.all(color: AppColors.dark.error, width: 2),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
