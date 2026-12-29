import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bwk.dart' show SpNetwork;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:secrets/secrets.dart' show SecretExtension;
import 'package:silent/metadata.dart';
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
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
      final metadata = SilentMetadata(
        gate: FakeSpFeatureGateUsecase(),
        readDefault: (_) async => Ok(seed.id),
        secret: secret,
        wallet: wallet,
        account: FakeSpAccountRepository(),
        create: create,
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
      expect(record.scanFloor, 0);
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
          account: (address: 'other', scanFloor: 0),
        ),
        isA<Err>(),
      );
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
}
