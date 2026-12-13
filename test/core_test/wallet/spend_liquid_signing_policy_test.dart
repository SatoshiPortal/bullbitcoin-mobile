import 'dart:io';

import 'package:ark/funding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:spend/setup.dart';
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:sync/write.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);

  test('signLiquid returns SpendSigningRefusedFailure without fetching secret when policy refuses', () async {
    final dir = Directory.systemTemp.createTempSync('spend-lq-policy-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keystore = FakeSecureStoragePlatform().install();
    final secrets = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => dir.path,
    );
    final secret = _ok(
      await secrets.import(
        words: [...List.filled(11, 'abandon'), 'about'],
        language: Language.english,
      ),
    );
    final key = WalletKey(id: 'lq', network: LiquidNetwork.testnet);
    final ct = _ok(
      await secret.derive.descriptors.liquid(network: LiquidNetwork.testnet),
    );
    final catalog = _Catalog(
      LiquidWalletDescriptor(
        key: key,
        scriptType: ScriptType.bip84,
        origin: 'fixture',
        combinedCtDescriptor: ct,
      ),
      secret.info.id,
    );
    final runtime = WalletNativeRuntime.open(
      catalog: catalog,
      reserved: const NoReservedAddresses(),
      inputReservations: NoInputReservations(),
      deleteCatalogEntry: (_) async => throw StateError('unused'),
      sync: ElectrumSync(
        connections: const NoConnections(),
        documentsDirectory: () async => throw StateError('unused'),
        readRevision: (_) async => throw StateError('unused'),
      ),
      documentsDirectory: () async => dir.path,
      freezes: MemoryFreezeStore(),
      connections: const NoConnections(),
    );
    addTearDown(() async => _ok(await runtime.close()));
    _ok(await runtime.initialize());
    final stamp = _ok(await runtime.readRevision(key)).stamp;
    final policy = _RefusingPolicy();
    final spend = Spend.open(
      sync: runtime,
      secrets: secrets,
      arkFunding: const ArkFundingSigningGuard(authority: null),
      signingPolicy: policy,
      catalog: catalog,
    );
    final reads = keystore.reads;

    final res = await spend.signLiquid(
      prepared: SpendFixtures.preparedLiquid(
        unsignedPset: 'pset',
        fee: Sats.zero,
        amountSent: Sats.zero,
        native: UnsignedSpend(
          revision: stamp,
          encoded: 'pset',
          inputs: [(txId: 'a' * 64, vout: 0)],
        ),
      ),
    );

    expect(
      res,
      isA<Err<SignedLiquidSpend, SpendFailure>>().having(
        (e) => e.failure,
        'failure',
        isA<SpendSigningRefusedFailure>(),
      ),
    );
    expect(policy.calls, hasLength(1));
    expect(policy.calls.single.$1, 'lq');
    expect(policy.calls.single.$2, LiquidNetwork.testnet);
    expect(policy.calls.single.$3, isEmpty);
    expect(keystore.reads, reads);
  });
}

T _ok<T, F extends Failure>(Result<T, F> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw StateError('${failure.runtimeType}'),
};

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

final class _Catalog implements WalletCatalogPort, SpendCatalog {
  final PublicWalletDescriptor d;
  final Fingerprint s;
  _Catalog(this.d, this.s);
  @override
  Future<Result<PublicWalletDescriptor, SyncFailure>> find(
    WalletKey key,
  ) async => key == d.key ? Ok(d) : const Err(SyncNotFoundFailure());
  @override
  Future<Result<List<PublicWalletDescriptor>, SyncFailure>> list() async =>
      Ok([d]);
  @override
  Future<Result<SpendWallet, SpendFailure>> resolve(String walletId) async =>
      Ok((key: d.key, signer: (fingerprint: s, scriptType: ScriptType.bip84)));
}
