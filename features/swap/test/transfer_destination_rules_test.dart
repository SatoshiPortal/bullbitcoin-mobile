import 'dart:convert';

import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/testing.dart';
import 'package:swap_feature/src/widgets/swap_to_wallet_dropdown.dart';
import 'package:swap_feature/swap_feature.dart';
import 'package:swap_feature/testing.dart';
import 'package:swaps/order_swaps.dart';

final class _Dest implements TransferDestination {
  @override
  final id = 'pa:regtest', label = 'Post-Apocalypse';
  @override
  final network = BitcoinNetwork.regtest;
  const _Dest();
  @override
  Future<BigInt?> balanceSat() async => BigInt.from(500);
  @override
  Future<String?> nextReceiveAddress() async => 'bcrt1pdest';
  @override
  Future<void> synchronize() async {}
}

final class _Assets extends CachingAssetBundle {
  static final _px = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );
  @override
  Future<ByteData> load(String k) async => k.startsWith('assets/logos/')
      ? ByteData.sublistView(_px)
      : rootBundle.load(k);
}

class _MockBloc extends Mock implements TransferBloc {}

void main() {
  TransferWallet tw(
    String id,
    TransferWalletKind k, [
    bool d = false,
    BitcoinNetwork n = .regtest,
  ]) => TransferWallet(
    id: id,
    label: d ? 'Post-Apocalypse' : id,
    kind: k,
    network: n,
    balance: BigInt.from(100000),
    canSend: !d,
    isDestination: d,
  );
  final u = Uri.http('a');
  final acc = ArkAccountId(
    parent: Fingerprint('00112233'),
    network: .regtest,
    serverIdentity: 'a',
  );
  final ark = ArkTransferContext(
    config: ArkAccountConfig(id: acc, arkUrl: u, primaryEsploraUrl: u),
    boardSourceWalletId: 'btc',
    snapshot: ArkSnapshot(
      account: acc,
      revision: 1,
      observedAt: DateTime(2026),
      stale: false,
    ),
  );

  test('InternalTransfer.failure enforces destination pair rules', () {
    final btc = tw('btc', .bitcoin),
        liq = tw('liq', .liquid),
        d = tw('pa', .bitcoin, true);
    SwapFailure? fail(TransferWallet f, TransferWallet t) =>
        InternalTransfer(from: f, to: t, ark: ark, rawAmount: '1000').failure;
    expect(fail(btc, d), isNull);
    expect(fail(liq, d), isA<SwapUnsupportedNetworkFailure>());
    expect(fail(tw('ark', .ark), d), isA<SwapUnsupportedNetworkFailure>());
    expect(fail(d, btc), isA<SwapUnsupportedNetworkFailure>());
    expect(
      fail(btc, tw('pa:m', .bitcoin, true, .mainnet)),
      isA<SwapUnsupportedNetworkFailure>(),
    );
  });

  testWidgets('form and dropdown filter destination wallets by From', (
    t,
  ) async {
    Future<void> pump(Widget home) async {
      await t.pumpWidget(
        DefaultAssetBundle(
          bundle: _Assets(),
          child: MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            home: home,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    await pump(
      InternalTransferForm(
        wallets: [
          tw('btc', .bitcoin),
          tw('liq', .liquid),
          tw('pa', .bitcoin, true),
        ],
        ark: ark,
        onContinue: (_) {},
        onExternal: () {},
      ),
    );
    bool hasId(String k, String id) => t
        .widget<BullDropdown<String>>(find.byKey(ValueKey(k)))
        .items
        .any((e) => e.value == id);
    expect(hasId('transfer-from', 'pa'), isFalse);
    expect(hasId('transfer-to', 'pa'), isTrue);
    await t.tap(find.byKey(const ValueKey('transfer-from')));
    await t.pumpAndSettle();
    await t.tap(find.text('liq').last);
    await t.pumpAndSettle();
    expect(hasId('transfer-to', 'pa'), isFalse);

    SwapWallet sw(String id, Network n) => SwapWallet(
      walletRegistrationForTesting(id: id, network: n, signer: .local),
      BigInt.from(100000),
      false,
    );
    final btc = sw('btc', BitcoinNetwork.regtest);
    final liq = sw('liq', LiquidNetwork.regtest);
    final btcM = sw('btc-m', BitcoinNetwork.mainnet);
    final destW = SwapWallet.destination(const _Dest());
    final bloc = _MockBloc();
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());
    final dd = find.byType(BullDropdown<SwapWallet>);
    for (final from in [liq, btcM, btc]) {
      when(() => bloc.state).thenReturn(
        TransferState(
          wallets: [liq, btc, btcM, destW],
          fromWallet: from,
          toWallet: btc,
        ),
      );
      await pump(
        Material(
          key: ValueKey(from.id),
          child: BlocProvider<TransferBloc>.value(
            value: bloc,
            child: const SwapToWalletDropdown(),
          ),
        ),
      );
      final w = t.widget<BullDropdown<SwapWallet>>(dd);
      expect(w.items.any((e) => e.value == destW), from == btc);
    }
  });
}
