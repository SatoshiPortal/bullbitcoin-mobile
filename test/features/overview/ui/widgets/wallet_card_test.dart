import 'package:overview_pages/overview_pages.dart'
    show OverviewLocalizations, WalletCard, WalletCardKind;
import 'package:bull_ui/app_theme.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:settings/testing.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullScrollableColumn,
        bullUiLocalizationsDelegate;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

class _MockSettingsCubit extends Mock implements SettingsCubit {}

Future<void> _pumpCard(
  WidgetTester tester, {
  required String title,
  required String description,
  required int balanceSat,
  bool inScrollableColumn = false,
  VoidCallback? onTap,
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settings = _MockSettingsCubit();
  when(() => settings.state).thenReturn(const SettingsState());
  when(() => settings.stream).thenAnswer((_) => const Stream.empty());

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: const [
        OverviewLocalizations.delegate,
        bullUiLocalizationsDelegate,
        ...appLocalizationsDelegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: MultiBlocProvider(
        providers: [
          BlocProvider<SettingsCubit>.value(value: settings),
          BitcoinPriceFixture.prices(),
        ],
        child: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: Scaffold(
            body: inScrollableColumn
                ? BullScrollableColumn(
                    children: [
                      WalletCard(
                        kind: WalletCardKind.bitcoin,
                        title: title,
                        description: description,
                        balanceSat: balanceSat,
                        onTap: onTap,
                      ),
                    ],
                  )
                : Column(
                    children: [
                      WalletCard(
                        kind: WalletCardKind.bitcoin,
                        title: title,
                        description: description,
                        balanceSat: balanceSat,
                        onTap: onTap,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('can be measured inside an intrinsic-height scrollable column', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      title: 'Instant payments',
      description: 'Liquid and Lightning',
      balanceSat: 66000,
      inScrollableColumn: true,
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Instant payments'), findsOneWidget);
  });

  testWidgets('a long label and a large balance fit a phone-width card', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      title: 'My imported cold storage wallet from the old laptop',
      description: 'Bitcoin network, watch-only descriptor wallet',
      balanceSat: 100000000000, // 1,000 BTC
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('100,000,000,000'), findsOneWidget);
  });

  testWidgets('centres its content vertically in the flat row', (tester) async {
    await _pumpCard(
      tester,
      title: 'Secure Bitcoin',
      description: 'Bitcoin network',
      balanceSat: 0,
    );

    final row = tester.getRect(find.byType(WalletCard));
    final amount = tester.getRect(find.text('0 sats'));
    expect(amount.center.dy, moreOrLessEquals(row.center.dy, epsilon: 1.0));
  });

  testWidgets('a card without an action is a bordered tile with no chevron', (
    tester,
  ) async {
    await _pumpCard(
      tester,
      title: 'Secure Bitcoin',
      description: 'Bitcoin network',
      balanceSat: 0,
    );

    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(
      find.descendant(
        of: find.byType(WalletCard),
        matching: find.byType(Divider),
      ),
      findsNothing,
    );
  });

  testWidgets('a tappable card shows a chevron and reports the tap', (
    tester,
  ) async {
    var taps = 0;
    await _pumpCard(
      tester,
      title: 'Secure Bitcoin',
      description: 'Bitcoin network',
      balanceSat: 0,
      onTap: () => taps++,
    );

    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await tester.tap(find.byType(WalletCard));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });
}
