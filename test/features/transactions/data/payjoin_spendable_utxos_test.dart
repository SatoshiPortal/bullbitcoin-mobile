import 'dart:typed_data';

import 'package:ark/funding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:transactions/testing.dart';

final class _Inventory extends Mock implements WalletInventory {}

void main() {
  const walletId = 'wallet';
  final network = BitcoinNetwork.testnet;
  final key = WalletKey(id: walletId, network: network);
  final available = (txId: '11' * 32, vout: 0);
  final frozen = (txId: '22' * 32, vout: 1);
  late _Inventory inventory;

  PayjoinWalletAdapter build(Set<Outpoint> frozenOutpoints) =>
      PayjoinWalletAdapter(
        Secrets(
          authority: unlockedSessionAuthority(),
          scratchDirectory: () async => '/tmp',
        ),
        (_) async => Ok(
          await testWallet(
            key: key,
            frozen: frozenOutpoints,
            coins: [
              for (final outpoint in [available, frozen])
                BitcoinCoin(
                  outpoint: outpoint,
                  amountSat: BigInt.from(50000 + outpoint.vout),
                  scriptPubkey: Uint8List.fromList([
                    0x00,
                    0x14,
                    ...List.filled(20, outpoint.vout + 1),
                  ]),
                  address: null,
                  keychain: Keychain.external,
                  confirmations: outpoint.vout + 1,
                ),
            ],
          ),
        ),
        inventory,
        const ArkFundingSigningGuard(authority: null),
        const UnrestrictedSigningPolicy(),
        captureOwnership: (_) async =>
            throw StateError('no ownership capture expected'),
        annotatePayjoin: (
          _,
          _, {
          required expectedLifecycle,
          catalogueIsCurrent,
        }) async => throw StateError('no payjoin annotation expected'),
      );

  Future<List<Outpoint>> candidates(Set<Outpoint> frozenOutpoints) async => [
    for (final utxo in (await build(
      frozenOutpoints,
    ).spendableUtxos(walletId: walletId, network: network)).coins)
      utxo.outpoint,
  ];

  setUp(() {
    inventory = _Inventory();
    when(() => inventory.readWallet(any())).thenAnswer(
      (_) async => Ok(
        walletRegistrationForTesting(
          id: walletId,
          network: network,
          signer: WalletSigner.local,
          secretFingerprint: Fingerprint('73c5da0a'),
        ),
      ),
    );
  });

  test('the receiver offers only spendable coins to the PDK', () async {
    expect(await candidates({frozen}), [available]);
  });

  test('the receiver offers no candidate when every coin is frozen', () async {
    expect(await candidates({available, frozen}), isEmpty);
  });
}
