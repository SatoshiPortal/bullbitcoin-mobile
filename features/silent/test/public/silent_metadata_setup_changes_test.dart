import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/metadata.dart';
import 'package:silent/src/domain/usecases/create_sp_wallet_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_backend_defaults_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_secret_usecase.dart';
import 'package:silent/src/domain/usecases/get_sp_wallet_usecase.dart';

import '../sp_fakes.dart';

class _Wallet extends Mock implements GetSpWalletUsecase {}

class _Create extends Mock implements CreateSpWalletUsecase {}

class _Secret extends Mock implements GetSpSecretUsecase {}

void main() {
  test('only a setup change reaches the metadata backup', () async {
    final account = FakeSpAccountRepository();
    addTearDown(account.disposeStreams);
    final metadata = SilentMetadata(
      gate: FakeSpFeatureGateUsecase(),
      readDefault: (_) async => Ok(Fingerprint('01234567')),
      secret: _Secret(),
      wallet: _Wallet(),
      account: account,
      config: FakeSpBackendConfigRepository(),
      create: _Create(),
      backendDefaults: GetSpBackendDefaultsUsecase(probe: FakeSpBackendProbe()),
    );
    final events = <void>[];
    final subscription = metadata.setupChanges.listen((_) => events.add(null));
    addTearDown(subscription.cancel);

    expect(metadata.setupChanges.isBroadcast, isTrue);
    account
      ..notifyBalanceChanged(Sats.zero)
      ..notifyChainTipChanged(123)
      ..notifySetupChanged()
      ..notifySetupChanged();
    await pumpEventQueue();
    expect(
      events,
      hasLength(2),
      reason: 'balances and chain tips are not metadata; creation and revocation are',
    );
  });
}
