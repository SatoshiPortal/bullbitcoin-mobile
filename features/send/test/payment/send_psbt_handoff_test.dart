import 'testing/send_test_localizations.dart';

import 'package:send/setup.dart' show SendLocalizations;
import 'package:secrets/secrets.dart' show WalletSigner;

import 'testing/send_source_fixture.dart';

import 'package:signers/routes.dart';
import 'package:send/src/payment/presentation/bloc/send_cubit.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:send/src/payment/presentation/send_wallet_view.dart';
import 'package:send/src/payment/public/send_psbt_handoff.dart';
import 'package:send/src/payment/views/send_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, Sats;
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';

class _Send extends Mock implements SendCubit {}

void main() {
  final wallet = sendSourceFixture(
    id: 'public-fixture',
    network: BitcoinNetwork.testnet,
    signer: WalletSigner.remote,
    signerDevice: null,
    balanceSat: BigInt.zero,
  );
  for (final (confirm, stale) in [
    (true, false),
    (true, true),
    (false, false),
  ]) {
    testWidgets('Send signature reader: confirmed=$confirm stale=$stale', (
      tester,
    ) async {
      final cubit = _Send();
      final prepared = SpendFixtures.preparedBitcoin(
        unsignedPsbt: 'original',
        fee: Sats.zero,
      );
      when(() => cubit.preparedBitcoin).thenReturn(prepared);
      when(() => cubit.state).thenReturn(
        SendState(
          selectedWallet: SendWalletBitcoin(wallet),
          unsignedPsbt: 'original',
        ),
      );
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => cubit.updateSignedBitcoinTx('signed', prepared: prepared))
          .thenAnswer((_) async => true);
      final requests = <(PreparedBitcoinSpend, BitcoinNetwork)>[];
      final services = GetIt.asNewInstance();
      addTearDown(services.reset);
      final feature = SignersFeature.mount(
        services: services,
        writeNfc: (_, _, _, _) async {},
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: ShowPsbtButton()),
          ),
          ...feature.routes,
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        BlocProvider<SendCubit>.value(
          value: cubit,
          child: SendPsbtHandoff(
            openReader: (_, psbt, source) async {
              requests.add((psbt, source));
              return 'signed';
            },
            child: MaterialApp.router(
              routerConfig: router,
              theme: ThemeData(extensions: testBullExtensions),
              localizationsDelegates: const [
                bullUiLocalizationsDelegate,
                ...sendTestLocalizationsDelegates,
              ],
              supportedLocales: SendLocalizations.supportedLocales,
            ),
          ),
        ),
      );
      final context = tester.element(find.byType(ShowPsbtButton));
      final loc = SendLocalizations.of(context);
      await tester.tap(find.text(loc.sendShowPsbt.toUpperCase()));
      await tester.pumpAndSettle();
      if (stale) {
        when(() => cubit.preparedBitcoin).thenReturn(
          SpendFixtures.preparedBitcoin(
            unsignedPsbt: 'original',
            fee: Sats.zero,
          ),
        );
        when(() => cubit.state).thenReturn(
          SendState(
            selectedWallet: SendWalletBitcoin(
              sendSourceFixture(
                id: 'changed',
                network: BitcoinNetwork.testnet,
                signer: WalletSigner.remote,
                balanceSat: BigInt.zero,
              ),
            ),
            unsignedPsbt: 'changed',
          ),
        );
      }
      if (confirm) {
        await tester.tap(
          find.text(
            SignersLocalizations.of(context).psbtFlowDone.toUpperCase(),
          ),
        );
      } else {
        router.pop();
      }
      await tester.pumpAndSettle();
      expect(
        requests,
        confirm && !stale ? [(prepared, BitcoinNetwork.testnet)] : isEmpty,
      );
      if (confirm && !stale) {
        verify(() => cubit.updateSignedBitcoinTx('signed', prepared: prepared))
            .called(1);
      } else {
        verifyNever(
          () => cubit.updateSignedBitcoinTx('signed', prepared: prepared),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
}
