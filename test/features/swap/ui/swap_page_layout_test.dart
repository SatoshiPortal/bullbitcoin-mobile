import 'package:secrets/testing.dart';
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInput, bullUiLocalizationsDelegate;

import 'dart:async';

import 'package:spend/legacy_exceptions.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:swap_feature/testing.dart';
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;
import 'package:bb_mobile/localizations.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockTransferBloc extends Mock implements TransferBloc {}

final _wallet = SwapWallet(
  walletRegistrationForTesting(
    id: 'wallet-1',
    network: BitcoinNetwork.testnet,
    isDefault: false,
    signer: WalletSigner.local,
  ),
  BigInt.from(100000),
  false,
);

void main() {
  Future<Rect> continueRect(WidgetTester tester, TransferState state) async {
    final bloc = _MockTransferBloc();
    when(() => bloc.state).thenReturn(state);
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          SwapLocalizations.delegate,
          ...appLocalizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<TransferBloc>.value(
          value: bloc,
          child: const SwapView(),
        ),
      ),
    );
    await tester.pump();

    return tester.getRect(find.text('CONTINUE'));
  }

  testWidgets('Continue stays pinned at the bottom whatever is toggled', (
    tester,
  ) async {
    final internal = await continueRect(
      tester,
      TransferState(fromWallet: _wallet),
    );
    final external = await continueRect(
      tester,
      TransferState(fromWallet: _wallet, sendToExternal: true),
    );
    final consolidating = await continueRect(
      tester,
      TransferState(fromWallet: _wallet, consolidationRequired: true),
    );

    expect(external, internal);
    expect(consolidating, internal);
    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(internal.bottom, greaterThan(screenHeight - 100));
  });

  testWidgets(
    '320x480 with keyboard open keeps Continue pinned and amount reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      addTearDown(tester.view.reset);

      final beforeScroll = await continueRect(
        tester,
        TransferState(fromWallet: _wallet),
      );
      expect(tester.takeException(), isNull);
      expect(beforeScroll.bottom, lessThanOrEqualTo(300));

      final amount = find.byType(BullAmountInput);
      await tester.ensureVisible(amount);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('CONTINUE')).bottom,
        closeTo(beforeScroll.bottom, 1),
      );
    },
  );

  testWidgets('a swap creation error scrolls into view above the actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final states = StreamController<TransferState>.broadcast();
    addTearDown(states.close);
    final initial = TransferState(
      fromWallet: _wallet,
      consolidationRequired: true,
    );
    final bloc = _MockTransferBloc();
    when(() => bloc.state).thenReturn(initial);
    when(() => bloc.stream).thenAnswer((_) => states.stream);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          SwapLocalizations.delegate,
          ...appLocalizationsDelegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<TransferBloc>.value(
          value: bloc,
          child: const SwapView(),
        ),
      ),
    );
    await tester.pump();

    final failed = initial.copyWith(
      swapCreationException: InsufficientFundsSwapException(),
    );
    when(() => bloc.state).thenReturn(failed);
    states.add(failed);
    // Deliver the stream event and build the error, start the scroll, then finish it.
    await tester.pump(Duration.zero);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final error = tester.getRect(find.text('Insufficient Funds'));
    final actions = tester.getRect(find.text('CONTINUE'));
    expect(error.bottom, lessThanOrEqualTo(actions.top));
  });

  testWidgets('the amount cannot be edited while the swap is created', (
    tester,
  ) async {
    await continueRect(
      tester,
      TransferState(fromWallet: _wallet, isCreatingSwap: true),
    );
    expect(
      tester.widget<BullAmountInput>(find.byType(BullAmountInput)).readOnly,
      isTrue,
    );
  });
}
