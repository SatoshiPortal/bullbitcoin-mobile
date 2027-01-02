import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bwk.dart' show SpNetwork;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/secrets.dart' show SecretExtension;
import 'package:silent/metadata.dart';
import 'package:silent/src/domain/entities/sp_backend_defaults.dart';
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_backend_defaults_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';

import '../sp_fakes.dart';

class _Wallet extends Mock implements GetSpWalletUsecase {}

class _Create extends Mock implements CreateSpWalletUsecase {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async => BullSdk.init());

  test(
    'only the active default seed can recover its public Silent account',
    () async {
      const network = BitcoinNetwork.mainnet;
      final seed = await spSecret();
      final derived = await seed.silentPayments.publicAddress(
        network: SpNetwork.bitcoin,
      );
      final address = derived.fold(
        (s) => s,
        (failure) => fail('${failure.runtimeType}'),
      );
      final wallet = _Wallet();
      final create = _Create();
      final secret = MockGetSpSecretUsecase();
      when(() => wallet.execute()).thenAnswer(
        (_) async => Ok(
          SilentWallet(
            network: network,
            spAddress: address,
            balance: SilentBalance(
              confirmedSat: Sats.zero,
              totalUnifiedSat: Sats.zero,
              spendableSat: Sats.zero,
            ),
            isScanning: false,
            lastScannedHeight: 999,
          ),
        ),
      );
      when(() => secret.execute(network)).thenAnswer((_) async => Ok(seed));
      final config = FakeSpBackendConfigRepository();
      await config.save(spBackendConfig(network: network));
      final metadata = SilentMetadata(
        gate: FakeSpFeatureGateUsecase(),
        readDefault: (_) async => Ok(seed.id),
        secret: secret,
        wallet: wallet,
        account: FakeSpAccountRepository(),
        config: config,
        create: create,
        backendDefaults: GetSpBackendDefaultsUsecase(
          probe: FakeSpBackendProbe(),
        ),
      );
      final captured = await metadata.capture(
        network: network,
        parent: seed.id,
        current: () => true,
      );
      final record = captured.fold(
        (v) => v,
        (failure) => fail('${failure.runtimeType}'),
      );
      if (record == null) fail('The configured account must be captured');
      expect(record.address, address);
      expect(record.origin, '[${seed.id.hex}/352h/0h/0h]');
      // Unknown until a scan is given a start block.
      expect(record.birthdayHeight, isNull);
      await config.recordBirthdayHeight(912345);
      final born = await metadata.capture(
        network: network,
        parent: seed.id,
        current: () => true,
      );
      expect(born.fold((v) => v?.birthdayHeight, (_) => null), 912345);
      final other = await metadata.capture(
        network: network,
        parent: Fingerprint('deadbeef'),
        current: () => true,
      );
      expect(other.fold((v) => v, (_) => fail('Unexpected failure')), isNull);
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => true,
          account: record,
        ),
        isA<Ok>(),
      );
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => true,
          account: (
            address: 'other',
            origin: record.origin,
            birthdayHeight: null,
          ),
        ),
        isA<Err>(),
      );
      // The right address at a path this wallet is not derived at.
      for (final origin in [
        '[${seed.id.hex}/352h/0h/1h]',
        '[deadbeef/352h/0h/0h]',
      ]) {
        expect(
          await metadata.restore(
            network: network,
            parent: seed.id,
            current: () => true,
            account: (address: address, origin: origin, birthdayHeight: null),
          ),
          isA<Err>(),
        );
      }
      // A backup written before the path was kept still restores.
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => true,
          account: (address: address, origin: null, birthdayHeight: null),
        ),
        isA<Ok>(),
      );
      // The account already here takes an archived birthday only when it is
      // lower than its own.
      for (final (archived, kept) in [(950000, 912345), (850000, 850000)]) {
        expect(
          await metadata.restore(
            network: network,
            parent: seed.id,
            current: () => true,
            account: (
              address: address,
              origin: record.origin,
              birthdayHeight: archived,
            ),
          ),
          isA<Ok>(),
        );
        expect(config.birthday, kept);
      }
      expect(
        await metadata.restore(
          network: network,
          parent: seed.id,
          current: () => false,
          account: record,
        ),
        isA<Err>(),
      );
      verifyZeroInteractions(create);
    },
  );

  for (final (network, spNetwork, path) in [
    (BitcoinNetwork.mainnet, SpNetwork.bitcoin, '352h/0h/0h'),
    (BitcoinNetwork.regtest, SpNetwork.regtest, '352h/1h/0h'),
  ]) {
    test(
      'a ${network.name} restore creates the account with the archived birthday',
      () async {
        final seed = await spSecret();
        final address = (await seed.silentPayments.publicAddress(
          network: spNetwork,
        )).fold((s) => s, (failure) => fail('${failure.runtimeType}'));
        final wallet = _Wallet();
        final create = _Create();
        final secret = MockGetSpSecretUsecase();
        // No account on this phone yet.
        when(() => wallet.execute()).thenAnswer((_) async => const Ok(null));
        when(() => secret.execute(network)).thenAnswer((_) async => Ok(seed));
        when(
          () => create.execute(
            network: network,
            blindbitUrl: any(named: 'blindbitUrl'),
            electrumUrl: any(named: 'electrumUrl'),
            scanFromNow: false,
            recovery: any(named: 'recovery'),
          ),
        ).thenAnswer((_) async => const Ok(null));
        final metadata = SilentMetadata(
          gate: FakeSpFeatureGateUsecase(),
          readDefault: (_) async => Ok(seed.id),
          secret: secret,
          wallet: wallet,
          account: FakeSpAccountRepository(),
          config: FakeSpBackendConfigRepository(),
          create: create,
          backendDefaults: GetSpBackendDefaultsUsecase(
            probe: FakeSpBackendProbe()
              ..regtestDefaults = const Ok(
                SpBackendDefaults(
                  blindbitUrl: 'http://blindbit',
                  electrumUrl: 'tcp://electrum:1',
                ),
              ),
            resolveRegtestProfile: () => null,
          ),
        );

        expect(
          await metadata.restore(
            network: network,
            parent: seed.id,
            current: () => true,
            account: (
              address: address,
              origin: '[${seed.id.hex}/$path]',
              birthdayHeight: 850000,
            ),
          ),
          isA<Ok>(),
        );

        final recovery =
            verify(
                  () => create.execute(
                    network: network,
                    blindbitUrl: any(named: 'blindbitUrl'),
                    electrumUrl: any(named: 'electrumUrl'),
                    scanFromNow: false,
                    recovery: captureAny(named: 'recovery'),
                  ),
                ).captured.single
                as SilentRecovery;
        expect(recovery.parent, seed.id);
        expect(recovery.birthdayHeight, 850000);
      },
    );
  }
}
