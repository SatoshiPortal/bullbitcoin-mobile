import 'package:ark/funding.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:transactions/testing.dart';

class _Inventory extends Mock implements WalletInventory {}

final class _RefusingPolicy implements SigningPolicy {
  final calls = <(String, Network, List<String>)>[];

  @override
  Future<bool> allows({
    required String walletId,
    required Network network,
    required List<String> outputAddresses,
  }) async {
    calls.add((walletId, network, outputAddresses));
    return false;
  }
}

void main() {
  test('PayjoinWalletAdapter throws PayjoinSpendBlockedException without fetching secret when policy refuses', () async {
    final inventory = _Inventory();
    when(() => inventory.readWallet('w')).thenAnswer(
      (_) async => Ok(
        walletRegistrationForTesting(
          id: 'w',
          network: BitcoinNetwork.regtest,
          signer: WalletSigner.local,
          secretFingerprint: Fingerprint('73c5da0a'),
        ),
      ),
    );
    final keystore = FakeSecureStoragePlatform().install();
    var opened = 0;
    final policy = _RefusingPolicy();
    final adapter = PayjoinWalletAdapter(
      Secrets(
        authority: unlockedSessionAuthority(),
        scratchDirectory: () async => '/tmp',
      ),
      (_) async {
        opened++;
        throw StateError('unused');
      },
      inventory,
      const ArkFundingSigningGuard(authority: null),
      policy,
      captureOwnership: (_) async => throw StateError('unused'),
      annotatePayjoin: (
        _,
        _, {
        required expectedLifecycle,
        catalogueIsCurrent,
      }) async => throw StateError('unused'),
    );

    await expectLater(
      adapter.signPsbt(
        walletId: 'w',
        network: BitcoinNetwork.regtest,
        psbt: 'psbt',
      ),
      throwsA(
        isA<PayjoinSpendBlockedException>().having(
          (e) => e.busy,
          'busy',
          isFalse,
        ),
      ),
    );
    expect(policy.calls, hasLength(1));
    expect(policy.calls.single.$1, 'w');
    expect(policy.calls.single.$2, BitcoinNetwork.regtest);
    expect(policy.calls.single.$3, isEmpty);
    expect(keystore.reads, 0);
    expect(opened, 0);
  });
}
