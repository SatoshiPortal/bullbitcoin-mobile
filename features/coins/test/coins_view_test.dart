import 'dart:async';
import 'dart:ui' show ImageByteFormat;

import 'package:bitcoin_price/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullShortcut, BullTopBar, bullUiLocalizationsDelegates;
import 'package:coins/src/coins_route_view.dart';
import 'package:coins/src/presentation/coins_cubit.dart';
import 'package:coins/src/presentation/coins_state.dart';
import 'package:coins/testing.dart';
import 'package:coins_pages/coins_pages.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:labels/labels.dart' show LabelSystem;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, Outpoint;

class _MockCoinsCubit extends Mock implements CoinsCubit {}

void main() {
  testWidgets('the Coins refresh paints red above the opaque wallet summary', (
    tester,
  ) async {
    const canvas = ValueKey('coins canvas');
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24);
    addTearDown(tester.view.reset);
    final cubit = _MockCoinsCubit();
    final work = Completer<void>();
    final coin = walletUtxoFixture(
      walletId: 'wallet',
      txId: 'coin',
      sats: 75000,
    );
    when(() => cubit.state).thenReturn(
      CoinsState(walletId: 'wallet', status: CoinsStatus.ready, utxos: [coin]),
    );
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(cubit.refresh).thenAnswer((_) => work.future);
    await tester.pumpWidget(
      RepaintBoundary(
        key: canvas,
        child: MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light)
              .copyWith(platform: TargetPlatform.android),
          localizationsDelegates: [
            CoinsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: CoinsLocalizations.supportedLocales,
          home: MultiBlocProvider(
            providers: [
              BlocProvider<CoinsCubit>.value(value: cubit),
              BitcoinPriceFixture.prices(),
            ],
            child: CoinsView(
              labelName: (_, label) => label,
              onSend: (_) async {},
              onSweep: (_) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CoinsPage), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 360));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 400));
    final line = find.byKey(const ValueKey('bull-refresh-progress'));
    final y = tester.getTopLeft(line).dy;
    expect(y, tester.getBottomLeft(find.byType(BullTopBar)).dy);
    expect(find.byKey(const ValueKey('bull-refresh-cubes')), findsOneWidget);
    verify(cubit.refresh).called(1);

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(canvas),
    );
    final redPixels = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final pixels = await image.toByteData(format: ImageByteFormat.rawRgba);
        if (pixels == null) fail('Expected the rendered Coins pixels');
        var count = 0;
        for (var row = y.floor(); row < y.ceil() + 2; row++) {
          for (var col = 0; col < image.width; col++) {
            final i = (row * image.width + col) * 4;
            if (pixels.getUint8(i) - pixels.getUint8(i + 1) > 80 &&
                pixels.getUint8(i + 1) < 100 &&
                pixels.getUint8(i + 2) < 100) {
              count++;
            }
          }
        }
        return count;
      } finally {
        image.dispose();
      }
    });
    expect(redPixels, greaterThan(10));
    work.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a system label is named as the user reads it', (tester) async {
    final cubit = _MockCoinsCubit();
    when(() => cubit.state).thenReturn(
      CoinsState(
        walletId: 'wallet',
        status: CoinsStatus.ready,
        utxos: [
          walletUtxoFixture(
            walletId: 'wallet',
            txId: 'coin',
            labels: [LabelSystem.exchangeBuy.label, 'Rent'],
          ),
        ],
      ),
    );
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          CoinsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: CoinsLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<CoinsCubit>.value(value: cubit),
            BitcoinPriceFixture.prices(),
          ],
          child: CoinsView(
            labelName: (_, label) =>
                label == LabelSystem.exchangeBuy.label ? 'Buy' : label,
            onSend: (_) async {},
            onSweep: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Buy'), findsOneWidget);
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text(LabelSystem.exchangeBuy.label), findsNothing);
  });

  for (final isSweep in [false, true]) {
    final action = isSweep ? 'Sweep' : 'Send';

    testWidgets('$action returns to the selected coins screen', (tester) async {
      final utxo = walletUtxoFixture(
        walletId: 'wallet',
        txId: 'selected',
        sats: 75000,
      );
      final coinsCubit = _MockCoinsCubit();
      final coinsState = CoinsState(
        amountDisplay: (
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
          hideAmounts: false,
        ),
        walletId: utxo.walletId,
        utxos: [utxo],
        selecting: true,
        selectedOutpoints: {'${utxo.txId}:${utxo.vout}'},
      );
      Set<Outpoint>? openedOutpoints;
      bool? openedAsSweep;

      when(() => coinsCubit.state).thenReturn(coinsState);
      when(() => coinsCubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => coinsCubit.load()).thenAnswer((_) async {});

      final router = GoRouter(
        initialLocation: '/coins',
        routes: [
          GoRoute(
            path: '/coins',
            builder: (context, _) => BlocProvider<CoinsCubit>.value(
              value: coinsCubit,
              child: CoinsView(
                labelName: (_, label) => label,
                onSend: (outpoints) async {
                  openedOutpoints = outpoints;
                  openedAsSweep = false;
                  await context.push<void>('/transaction');
                },
                onSweep: (outpoints) async {
                  openedOutpoints = outpoints;
                  openedAsSweep = true;
                  await context.push<void>('/transaction');
                },
              ),
            ),
          ),
          GoRoute(
            path: '/transaction',
            builder: (_, _) =>
                Scaffold(appBar: AppBar(), body: Text('$action flow')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: [
            CoinsLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: CoinsLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.pump();

      await tester.tap(find.text(action));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('$action flow'), findsOneWidget);
      expect(openedAsSweep, isSweep);
      expect(openedOutpoints, {(txId: utxo.txId, vout: utxo.vout)});

      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('1 SELECTED'), findsOneWidget);
      expect(find.text('$action flow'), findsNothing);
      verify(() => coinsCubit.load()).called(1);
    });
  }

  Future<void> pumpSelectionScreen(
    WidgetTester tester,
    CoinsState state,
  ) async {
    final coinsCubit = _MockCoinsCubit();
    when(() => coinsCubit.state).thenReturn(state);
    when(() => coinsCubit.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          CoinsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: CoinsLocalizations.supportedLocales,
        home: BlocProvider<CoinsCubit>.value(
          value: coinsCubit,
          child: CoinsView(
            labelName: (_, label) => label,
            onSend: (_) async {},
            onSweep: (_) async {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'mixed frozen and unfrozen selection disables Send and Sweep and keeps Freeze',
    (tester) async {
      final frozen = walletUtxoFixture(
        walletId: 'wallet',
        txId: 'frozen',
        sats: 50000,
        isFrozen: true,
      );
      final unfrozen = walletUtxoFixture(
        walletId: 'wallet',
        txId: 'unfrozen',
        sats: 75000,
      );
      final coinsState = CoinsState(
        amountDisplay: (
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
          hideAmounts: false,
        ),
        walletId: 'wallet',
        utxos: [frozen, unfrozen],
        selecting: true,
        selectedOutpoints: {
          '${frozen.txId}:${frozen.vout}',
          '${unfrozen.txId}:${unfrozen.vout}',
        },
      );

      await pumpSelectionScreen(tester, coinsState);

      expect(shortcut(tester, 'Send').disabled, isTrue);
      expect(shortcut(tester, 'Sweep').disabled, isTrue);
      expect(shortcut(tester, 'Freeze').disabled, isFalse);
      expect(find.text('Unfreeze'), findsNothing);
    },
  );

  testWidgets(
    'all-frozen selection disables Send and Sweep and turns Freeze into Unfreeze',
    (tester) async {
      final frozen = walletUtxoFixture(
        walletId: 'wallet',
        txId: 'frozen',
        sats: 50000,
        isFrozen: true,
      );
      final coinsState = CoinsState(
        amountDisplay: (
          bitcoinUnit: BitcoinUnit.sats,
          currencyCode: 'USD',
          hideAmounts: false,
        ),
        walletId: 'wallet',
        utxos: [frozen],
        selecting: true,
        selectedOutpoints: {'${frozen.txId}:${frozen.vout}'},
      );

      await pumpSelectionScreen(tester, coinsState);

      expect(shortcut(tester, 'Send').disabled, isTrue);
      expect(shortcut(tester, 'Sweep').disabled, isTrue);
      expect(find.text('Freeze'), findsNothing);
      expect(shortcut(tester, 'Unfreeze').disabled, isFalse);
    },
  );
}

BullShortcut shortcut(WidgetTester tester, String label) =>
    tester.widget<BullShortcut>(find.widgetWithText(BullShortcut, label));
