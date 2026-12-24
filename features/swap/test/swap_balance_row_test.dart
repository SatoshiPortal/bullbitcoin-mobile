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
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/swap_l10n.dart';
import 'package:swap_feature/src/views/swap_view.dart';
import 'package:swap_feature/src/widgets/swap_balance_row.dart';

class _MockTransferBloc extends Mock implements TransferBloc {}

void main() {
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
