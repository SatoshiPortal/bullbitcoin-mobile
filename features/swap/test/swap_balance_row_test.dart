import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show
        SwapAmountField,
        SwapAvailableBalance,
        SwapLocalizations,
        SwapPage,
        SwapWalletPairField;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/swap_l10n.dart';
import 'package:swap_feature/src/views/swap_view.dart';
import 'package:swap_feature/src/widgets/swap_advanced_options_bottom_sheet.dart';
import 'package:swap_feature/src/widgets/swap_balance_row.dart';
import 'package:swap_feature/src/widgets/swap_coin_selection_bottom_sheet.dart';

class _MockTransferBloc extends Mock implements TransferBloc {}

void main() {
  testWidgets('Back from manual coin selection returns to advanced options', (
    tester,
  ) async {
    final bloc = _MockTransferBloc();
    when(() => bloc.state).thenReturn(const TransferState(utxos: []));
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: BullButton.primary(
              label: 'Open options',
              onPressed: () => BullBottomSheet.show<void>(
                context: context,
                child: BlocProvider<TransferBloc>.value(
                  value: bloc,
                  child: const SwapAdvancedOptionsBottomSheet(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        locale: const Locale('en'),
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          ...BullUiLocalizations.localizationsDelegates,
        ],
      ),
    );
    await tester.tap(find.text('Open options'));
    await tester.pumpAndSettle();

    final options = find.byType(SwapAdvancedOptionsBottomSheet);
    final manual = find.text(swapCopy('en').sendSelectCoinsManually);
    expect(options, findsOneWidget);
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(find.byType(SwapCoinSelectionBottomSheet), findsOneWidget);
    verify(() => bloc.add(const TransferEvent.loadUtxos())).called(1);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SwapCoinSelectionBottomSheet), findsNothing);
    expect(options, findsOneWidget);
    expect(manual.hitTestable(), findsOneWidget);
  });

  final noBalance = SwapWallet(
    walletRegistrationForTesting(id: 'wallet', network: BitcoinNetwork.mainnet),
    null,
    false,
  );

  Future<void> pump(
    WidgetTester tester,
    TransferState state, {
    Widget child = const SwapBalanceRow(),
    bool hideAmounts = false,
  }) async {
    final bloc = _MockTransferBloc();
    when(() => bloc.state).thenReturn(state);
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        locale: const Locale('en'),
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          ...BullUiLocalizations.localizationsDelegates,
        ],
        home: Scaffold(
          body: BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hideAmounts,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: BlocProvider<TransferBloc>.value(value: bloc, child: child),
          ),
        ),
      ),
    );
  }

  testWidgets('an unknown balance reads as loading while wallets load', (
    tester,
  ) async {
    await pump(tester, TransferState(fromWallet: noBalance, isStarting: true));
    expect(find.text('…'), findsOneWidget);
    expect(find.text(swapCopy('en').walletLoadFailed), findsNothing);
  });

  testWidgets('a balance still missing after loading says it failed', (
    tester,
  ) async {
    await pump(tester, TransferState(fromWallet: noBalance));
    expect(find.text('…'), findsNothing);
    expect(find.text(swapCopy('en').walletLoadFailed), findsOneWidget);
  });

  testWidgets(
    'the feature masks the available balance while amounts are hidden',
    (tester) async {
      final wallet = SwapWallet(
        walletRegistrationForTesting(
          id: 'wallet',
          network: BitcoinNetwork.mainnet,
        ),
        BigInt.from(123456),
        false,
      );
      final state = TransferState(fromWallet: wallet);

      await pump(tester, state);
      final amount = FormatAmount.sats(123456);
      expect(find.text(amount), findsOneWidget);

      await pump(tester, state, hideAmounts: true);
      expect(find.text(amount), findsNothing);
      expect(find.text('**'), findsOneWidget);
    },
  );

  testWidgets('legacy transfer mounts the same page and fields as Atlas', (
    tester,
  ) async {
    await pump(
      tester,
      const TransferState(amount: '125000'),
      child: const SwapView(),
    );
    expect(find.byType(SwapPage), findsOneWidget);
    expect(find.byType(SwapWalletPairField<SwapWallet>), findsOneWidget);
    expect(find.byType(BullTransferPairCard), findsOneWidget);
    expect(find.byType(SwapAmountField), findsOneWidget);
    expect(find.byType(SwapAvailableBalance), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
