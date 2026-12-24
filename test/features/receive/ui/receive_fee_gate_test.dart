import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:bb_mobile/localizations.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork, ScriptType;
import 'package:receive/receive.dart' show ReceiveWallet;
import 'package:receive/testing.dart';
import 'package:swaps/swaps.dart';

const _thousandSatInvoice =
    'lnbc10u1p59tufasp53yuqahahgct058zglxvhezp9nyz5fvt2kn2lsl6mg9qgsts8c72spp56hym2dpcyy0878h7q5h4t30cwclp9vd0tqpn4dns0a3mmspzkh9qdqqxqyp2xqcqz95rzjqg2n4jluz7ty6mn96krzje43zm7ylttjvcxcccg99tmm30s6lm4d6zzxeyqq28qqqqqqqqqqqqqqq9gq2y9qyysgqpmw883kkclyxpr2u8mg9pl47909yhtt83pjvt3qz3s9puyf39vdp4ar7zu47r4mfawkc2s99vm292udx9n3s5fnrjyngnsxkxn2l60qpn65s0t';

class _Receive extends Mock implements ReceiveBloc {}

ReceiveState _state({required String swapId, required int delivered}) {
  final wallet = ReceiveWallet(
    id: 'instant',
    label: 'Instant',
    network: LiquidNetwork.mainnet,
    scriptType: ScriptType.bip84,
    signsLocally: true,
    signerDevice: null,
    balanceSat: BigInt.zero,
  );
  return ReceiveState(
    type: ReceiveType.lightning,
    wallet: wallet,
    walletAdmitted: true,
    inputAmountCurrencyCode: 'sats',
    inputAmount: '1000',
    confirmedAmountSat: 1000,
    lightningSwap: Swap.lnReceive(
      id: swapId,
      keyIndex: 0,
      type: SwapType.lightningToLiquid,
      status: SwapStatus.pending,
      network: LiquidNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      receiveWalletId: wallet.id,
      invoice: _thousandSatInvoice,
      expectedOnchainAmount: delivered,
      fees: const SwapFees(boltzFee: 3, lockupFee: 20, claimFee: 15),
    ) as LnReceiveSwap,
  );
}

Future<void> _pump(WidgetTester tester, ReceiveState state) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final bloc = _Receive();
  when(() => bloc.state).thenReturn(state);
  when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: const [
        ReceiveLocalizations.delegate,
        bullUiLocalizationsDelegate,
        ...appLocalizationsDelegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: BlocProvider<ReceiveBloc>.value(
        value: bloc,
        child: const Scaffold(body: ReceiveQrContainer()),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a swap delivering far less hides the invoice behind one '
      'warning', (tester) async {
    await _pump(tester, _state(swapId: 'short', delivered: 100));

    expect(find.byType(BullQrCode), findsNothing);
    expect(find.text(_thousandSatInvoice), findsNothing);
    expect(find.byType(BullNotice), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Show invoice anyway'));
    await tester.pump();

    expect(find.byType(BullQrCode), findsOneWidget);
    expect(find.byType(BullNotice), findsOneWidget);
    expect(find.bySemanticsLabel('Show invoice anyway'), findsNothing);
  });

  testWidgets('an honest swap shows the invoice with no warning', (
    tester,
  ) async {
    await _pump(tester, _state(swapId: 'honest', delivered: 977));

    expect(find.byType(BullQrCode), findsOneWidget);
    expect(find.byType(BullNotice), findsNothing);
    expect(find.bySemanticsLabel('Show invoice anyway'), findsNothing);
  });
}
