import 'package:drift/native.dart';
import 'package:primitives/primitives.dart' show Err, NetworkEnv, Ok;
import 'package:swaps/src/data/db/boltz_swaps_database.dart';
import 'package:swaps/src/data/drift_zero_conf_setting_repository.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/entities/zero_conf_policy.dart';
import 'package:test/test.dart';

void main() {
  late BoltzSwapsDatabase db;
  late DriftZeroConfSettingRepository settings;

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    settings = DriftZeroConfSettingRepository(db);
  });

  tearDown(() => db.close());

  Future<ZeroConfPolicy> read(NetworkEnv environment) async =>
      switch (await settings.read(environment)) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };

  Future<void> write(NetworkEnv environment, ZeroConfPolicy policy) async =>
      expect(
        await settings.write(environment, policy),
        isA<Ok<void, SwapsFailure>>(),
      );

  test('an environment never set accepts liquid only', () async {
    final policy = await read(NetworkEnv.mainnet);

    expect(policy.liquid, isTrue);
    expect(policy.bitcoin, isFalse);
  });

  test('a stored choice is read back and replaces the one before', () async {
    await write(
      NetworkEnv.mainnet,
      const ZeroConfPolicy(bitcoin: true, liquid: false),
    );
    expect(
      await read(NetworkEnv.mainnet),
      const ZeroConfPolicy(bitcoin: true, liquid: false),
    );

    await write(NetworkEnv.mainnet, const ZeroConfPolicy());
    expect(await read(NetworkEnv.mainnet), const ZeroConfPolicy());
  });

  test('the engine reads the stored choice', () async {
    await write(NetworkEnv.mainnet, const ZeroConfPolicy(bitcoin: true));

    expect(
      await settings.readOrNone(NetworkEnv.mainnet),
      const ZeroConfPolicy(bitcoin: true),
    );
  });

  test('each environment keeps its own choice', () async {
    await write(NetworkEnv.testnet, const ZeroConfPolicy(bitcoin: true));

    expect(await read(NetworkEnv.testnet), const ZeroConfPolicy(bitcoin: true));
    expect(await read(NetworkEnv.mainnet), const ZeroConfPolicy());
  });

  test('a store that cannot be read is a failure, and accepts nothing '
      'unconfirmed', () async {
    await db.customStatement('DROP TABLE zero_conf_settings');

    expect(
      await settings.read(NetworkEnv.mainnet),
      isA<Err<ZeroConfPolicy, SwapsFailure>>(),
    );
    expect(await settings.readOrNone(NetworkEnv.mainnet), ZeroConfPolicy.none);
  });

  test('the choice names the chain it is asked about', () {
    const policy = ZeroConfPolicy(bitcoin: true, liquid: false);

    expect(policy.accepts(isLiquid: false), isTrue);
    expect(policy.accepts(isLiquid: true), isFalse);
    expect(ZeroConfPolicy.none.accepts(isLiquid: true), isFalse);
    expect(ZeroConfPolicy.none.accepts(isLiquid: false), isFalse);
  });
}
