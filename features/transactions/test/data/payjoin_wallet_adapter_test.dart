import 'dart:io';
import 'dart:typed_data';

import 'package:ark/ark.dart' show ArkWalletFailure;
import 'package:ark/funding.dart'
    show ArkFundingSigningAuthority, ArkFundingSigningGuard;
import 'package:bull_payjoin/bull_payjoin.dart'
    show PayjoinSpendBlockedException;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:transactions/src/data/payjoin_wallet_adapter.dart';

/// Synthetic unsigned PSBT with one witness UTXO; no keys or signatures.
const _psbt =
    'cHNidP8BAFICAAAAARERERERERERERERERERERERERERERERERERERERERER'
    'AAAAAAD9////AaCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAA'
    'AAEBH2iHAQAAAAAAFgAUMzMzMzMzMzMzMzMzMzMzMzMzMzMAAA==';

final class _MockInventory extends Mock implements WalletInventory {}

/// Records the possible signer exposure without any Ark state.
final class _Admitted implements ArkFundingSigningAuthority {
  int admitted = 0;

  @override
  Future<Result<void, ArkWalletFailure>> recordOrdinarySigning({
    required String walletId,
    required BitcoinNetwork network,
    required String unsignedPsbt,
  }) async {
    admitted++;
    return const Ok(null);
  }
}

void main() {
  const walletId = 'published-vector';
  final network = BitcoinNetwork.regtest;
  final key = WalletKey(id: walletId, network: network);
  // The fixture's only input, reversed from its little-endian serialization.
  final frozen = decodeBitcoinPsbt(_psbt).inputs.single;
  final available = (txId: '22' * 32, vout: 1);

  late Directory directory;
  late _MockInventory inventory;
  late _Admitted admitted;

  PayjoinWalletAdapter build({required Set<Outpoint> frozenOutpoints}) {
    final coins = {frozen: BigInt.from(100000), available: BigInt.from(50000)};
    return PayjoinWalletAdapter(
      Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => directory.path,
      ),
      (_) async => Ok(
        await testWallet(
          key: key,
          frozen: frozenOutpoints,
          coins: [
            for (final MapEntry(key: outpoint, value: amount) in coins.entries)
              BitcoinCoin(
                outpoint: outpoint,
                amountSat: amount,
                scriptPubkey: Uint8List.fromList([
                  0x00,
                  0x14,
                  ...List.filled(20, outpoint.vout + 1),
                ]),
                address: null,
                keychain: Keychain.external,
                confirmations: 1,
              ),
          ],
        ),
      ),
      (_) async => BitcoinSpendStatus.ready,
      inventory,
      ArkFundingSigningGuard(authority: admitted),
    );
  }

  setUp(() {
    directory = Directory.systemTemp.createTempSync('payjoin-freeze-');
    admitted = _Admitted();
    inventory = _MockInventory();
    when(() => inventory.readWallet(walletId)).thenAnswer(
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

  tearDown(() => directory.deleteSync(recursive: true));

  test('the receiver never offers a frozen coin to a payjoin', () async {
    final utxos = await build(frozenOutpoints: {frozen})
        .spendableUtxos(walletId: walletId, network: network);
    expect([for (final utxo in utxos) utxo.outpoint], [available]);
  });

  test('a coin frozen after the proposal is refused before the key', () async {
    await expectLater(
      () =>
          build(frozenOutpoints: {frozen})
              .signPsbt(walletId: walletId, network: network, psbt: _psbt),
      throwsA(isA<PayjoinSpendBlockedException>()),
    );
    // The refusal happens before any secret is fetched.
    expect(admitted.admitted, 1);
  });

  test('an untracked coin is not refused by the freeze recheck', () async {
    // The frozen coin is another outpoint than the one this PSBT spends, so
    // the adapter proceeds to the key store: the empty test vault is the next,
    // unrelated failure.
    await expectLater(
      () =>
          build(frozenOutpoints: {available})
              .signPsbt(walletId: walletId, network: network, psbt: _psbt),
      throwsA(isNot(isA<PayjoinSpendBlockedException>())),
    );
  });
}
