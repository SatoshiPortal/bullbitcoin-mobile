import 'dart:io';

import 'package:ark/funding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:spend/setup.dart';
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart';
import 'package:sync/write.dart';

const _twoOutPsbt =
    'cHNidP8BAHECAAAAAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAAAAAAD/////'
    'AmDqAAAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiJMmgAAAAAAABYAFDMzMzMzMzMzMzMz'
    'MzMzMzMzMzMzAAAAAAABAR+ghgEAAAAAABYAFNDEo+8J6Ze26Z45flGP4+QaEYyhIgYC56sl'
    'N7XUnpcDCargbp5J82zhyf671E7I4NHMoLT5wxkYc8XaClQAAIABAACAAAAAgAAAAAAAAAAA'
    'AAAA';
const _opReturnPsbt =
    'cHNidP8BAGECAAAAAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAAAAAAD/////'
    'AmDqAAAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAAAAAZqBHRlc3QAAAAAAAEB'
    'H6CGAQAAAAAAFgAU0MSj7wnpl7bpnjl+UY/j5BoRjKEiBgLnqyU3tdSelwMJquBunknzbOHJ'
    '/rvUTsjg0cygtPnDGRhzxdoKVAAAgAEAAIAAAACAAAAAAAAAAAAAAAA=';
const _out1 = 'bcrt1qyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3zs4w3j0';
const _out2 = 'bcrt1qxvenxvenxvenxvenxvenxvenxvenxvenztev8a';

void main() {
  Future<
    ({Spend spend, WalletRevision stamp, FakeSecureStoragePlatform keystore})
  >
  openSpend(_FakePolicy policy) async {
    final dir = Directory.systemTemp.createTempSync('spend-policy-');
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
    final derived = _ok(
      await secret.derive.descriptors.bitcoin(
        network: BitcoinNetwork.regtest,
        scriptType: ScriptType.bip84,
      ),
    );
    final key = WalletKey(id: 'btc:regtest', network: BitcoinNetwork.regtest);
    final catalog = _Catalog(
      BitcoinWalletDescriptor(
        key: key,
        scriptType: ScriptType.bip84,
        origin: 'fixture',
        externalDescriptor: derived.external,
        internalDescriptor: derived.internal,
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
    final spend = Spend.open(
      sync: runtime,
      secrets: secrets,
      arkFunding: const ArkFundingSigningGuard(
        authority: null,
        installation: _UnprovisionedArk(),
      ),
      signingPolicy: policy,
      catalog: catalog,
    );
    return (spend: spend, stamp: stamp, keystore: keystore);
  }

  PreparedBitcoinSpend prep(String psbt, WalletRevision stamp) =>
      SpendFixtures.preparedBitcoin(
        unsignedPsbt: psbt,
        fee: Sats.fromInt(500),
        native: UnsignedSpend(
          revision: stamp,
          encoded: psbt,
          inputs: [(txId: '01' * 32, vout: 0)],
        ),
      );

  test('signBitcoin asks policy once with wallet id, network and two output addresses, and signs when allowed', () async {
    final policy = _FakePolicy(true);
    final env = await openSpend(policy);
    final reads = env.keystore.reads;
    final res = await env.spend.signBitcoin(
      prepared: prep(_twoOutPsbt, env.stamp),
    );
    expect(res, isA<Ok<SignedBitcoinSpend, SpendFailure>>());
    expect(policy.calls, hasLength(1));
    expect(policy.calls.single.$1, 'btc:regtest');
    expect(policy.calls.single.$2, BitcoinNetwork.regtest);
    expect(policy.calls.single.$3, [_out1, _out2]);
    expect(env.keystore.reads, greaterThan(reads));
  });

  test('signBitcoin returns SpendSigningRefusedFailure without fetching secret when refused', () async {
    final policy = _FakePolicy(false);
    final env = await openSpend(policy);
    final reads = env.keystore.reads;
    final res = await env.spend.signBitcoin(
      prepared: prep(_twoOutPsbt, env.stamp),
    );
    expect(
      res,
      isA<Err<SignedBitcoinSpend, SpendFailure>>().having(
        (e) => e.failure,
        'failure',
        isA<SpendSigningRefusedFailure>(),
      ),
    );
    expect(policy.calls, hasLength(1));
    expect(policy.calls.single.$1, 'btc:regtest');
    expect(policy.calls.single.$2, BitcoinNetwork.regtest);
    expect(policy.calls.single.$3, [_out1, _out2]);
    expect(env.keystore.reads, reads);
  });

  test('signBitcoin passes an empty output list to policy when any output is OP_RETURN', () async {
    final policy = _FakePolicy(true);
    final env = await openSpend(policy);
    final res = await env.spend.signBitcoin(
      prepared: prep(_opReturnPsbt, env.stamp),
    );
    expect(res, isA<Ok<SignedBitcoinSpend, SpendFailure>>());
    expect(policy.calls, hasLength(1));
    expect(policy.calls.single.$1, 'btc:regtest');
    expect(policy.calls.single.$2, BitcoinNetwork.regtest);
    expect(policy.calls.single.$3, isEmpty);
  });
}

T _ok<T, F extends Failure>(Result<T, F> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw StateError('${failure.runtimeType}'),
};

final class _FakePolicy implements SigningPolicy {
  final bool allow;
  final calls = <(String, Network, List<String>)>[];
  _FakePolicy(this.allow);
  @override
  Future<bool> allows({
    required String walletId,
    required Network network,
    required List<String> outputAddresses,
  }) async {
    calls.add((walletId, network, outputAddresses));
    return allow;
  }
}

final class _UnprovisionedArk implements ArkInstallationEvidence {
  const _UnprovisionedArk();
  @override
  Future<bool> remainsUnprovisioned() async => true;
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
