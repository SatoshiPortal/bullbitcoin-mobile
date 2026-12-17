import 'package:primitives/primitives.dart' show LiquidNetwork;
import 'package:swaps/swaps.dart' show AutoSwap, BoltzSwapsDatabase;
import 'package:swaps/src/data/auto_swap_settings_repository_impl.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _UpdateObserver extends QueryInterceptor {
  int updatedRows = 0;

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await executor.runUpdate(statement, args);
    updatedRows += rows;
    return rows;
  }
}

void main() {
  late BoltzSwapsDatabase database;
  late AutoSwapSettingsRepositoryImpl repository;
  late _UpdateObserver updates;

  setUp(() {
    updates = _UpdateObserver();
    database = BoltzSwapsDatabase(
      NativeDatabase.memory().interceptWith(updates),
    );
    repository = AutoSwapSettingsRepositoryImpl(database);
  });

  tearDown(() => database.close());

  test('a persisted row that breaks a rule still loads', () async {
    const legacy = AutoSwap(
      balanceThresholdSats: 10000,
      triggerBalanceSats: 15000,
      feeThresholdPercent: 50,
    );
    await repository.updateAutoSwapParams(LiquidNetwork.mainnet, legacy);
    final loaded = await repository.getAutoSwapParams(LiquidNetwork.mainnet);
    expect(loaded, legacy);
    expect(loaded.violation, isNotNull);
  });

  test('each Liquid network keeps its own settings', () async {
    const mainnet = AutoSwap(enabled: false, balanceThresholdSats: 111111);
    const testnet = AutoSwap(enabled: false, balanceThresholdSats: 222222);
    const regtest = AutoSwap(enabled: false, balanceThresholdSats: 333333);

    await repository.updateAutoSwapParams(LiquidNetwork.mainnet, mainnet);
    await repository.updateAutoSwapParams(LiquidNetwork.testnet, testnet);
    await repository.updateAutoSwapParams(LiquidNetwork.regtest, regtest);

    expect(await repository.getAutoSwapParams(LiquidNetwork.mainnet), mainnet);
    expect(await repository.getAutoSwapParams(LiquidNetwork.testnet), testnet);
    expect(await repository.getAutoSwapParams(LiquidNetwork.regtest), regtest);
  });

  test('an untouched network reads the disabled defaults', () async {
    const saved = AutoSwap(enabled: false, balanceThresholdSats: 111111);
    await repository.updateAutoSwapParams(LiquidNetwork.mainnet, saved);

    // Regtest starts from the same thresholds, disabled, and never inherits
    // mainnet's consent, recipient or blocking flags.
    final regtest = await repository.getAutoSwapParams(LiquidNetwork.regtest);
    expect(regtest, const AutoSwap(enabled: false));
    expect(regtest.enabled, isFalse);
    expect(regtest.balanceThresholdSats, const AutoSwap().balanceThresholdSats);
    expect(regtest.balanceThresholdSats, isNot(saved.balanceThresholdSats));
    expect(regtest.recipientWalletId, isNull);
    expect(await repository.getAutoSwapParams(LiquidNetwork.mainnet), saved);
  });

  test('writing one network never overwrites another', () async {
    const mainnet = AutoSwap(enabled: false, balanceThresholdSats: 111111);
    const regtest = AutoSwap(enabled: false, balanceThresholdSats: 333333);
    await repository.updateAutoSwapParams(LiquidNetwork.mainnet, mainnet);
    await repository.updateAutoSwapParams(LiquidNetwork.regtest, regtest);

    expect(await repository.getAutoSwapParams(LiquidNetwork.mainnet), mainnet);
    expect(
      await repository.getAutoSwapParams(LiquidNetwork.testnet),
      const AutoSwap(enabled: false),
    );
  });

  test('revoking an issued write rolls back the transaction', () async {
    const previous = AutoSwap(enabled: false, balanceThresholdSats: 100000);
    const edit = AutoSwap(enabled: false, balanceThresholdSats: 120000);
    await repository.updateAutoSwapParams(LiquidNetwork.mainnet, previous);
    final rowsBeforeEdit = updates.updatedRows;
    await repository.updateAutoSwapParams(
      LiquidNetwork.mainnet,
      edit,
      // Revoke only after SQLite confirms the update modified a row.
      canCommit: () => updates.updatedRows == rowsBeforeEdit,
    );
    expect(updates.updatedRows - rowsBeforeEdit, 1);
    expect(await repository.getAutoSwapParams(LiquidNetwork.mainnet), previous);
  });
}
