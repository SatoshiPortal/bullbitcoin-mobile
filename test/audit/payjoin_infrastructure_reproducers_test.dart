import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // One owner store serves every network: a build selects its transports, not
  // its database. A second cutover, a launch-time capture of the running
  // network, or a regtest namespace would bring back the split this guards.
  // The composition root's own store wiring is asserted where that wiring
  // lives; this guards the module that consumes it.
  test('Payjoin setup mounts one cutover for every network', () {
    final setup = File('features/transactions/lib/src/data/payjoin_setup.dart')
        .readAsStringSync();

    expect(
      setup,
      allOf(
        contains('cutover: locator<PayjoinCutover>(),'),
        isNot(contains('productionCutover')),
        isNot(contains('regtestCutover')),
        isNot(contains('isCurrent')),
        isNot(contains('captureProfile')),
        isNot(contains('regtest: true')),
      ),
    );
  });

  test('the canonical Drift target includes the Payjoin package schema', () {
    final makefile = File('makefile').readAsStringSync();
    final start = makefile.indexOf('drift-migrations:');
    final end = makefile.indexOf('\nios-simulator:', start);
    final target = makefile.substring(start, end);

    expect(
      target,
      contains('packages/bull_payjoin'),
      reason: 'make drift-migrations currently updates only the root database',
    );
    expect(
      File('packages/bull_payjoin/build.yaml').existsSync(),
      isTrue,
      reason: 'the package needs a committed schema baseline configuration',
    );
  });

  test('touched domain usecases do not import concrete data repositories', () {
    final paths = [
      'features/bull_exchange/lib/src/buy/presentation/buy_payjoin.dart',
      'features/transactions/lib/src/domain/usecases/get_transactions_usecase.dart',
      'features/transactions/lib/src/domain/usecases/get_transactions_by_tx_id_usecase.dart',
      'packages/spend/lib/src/domain/spend_catalog.dart',
    ];
    final violations = <String>[];

    for (final path in paths) {
      final imports = File(path).readAsLinesSync().where(
        (line) =>
            line.startsWith('import ') &&
            (line.contains('/data/') || line.contains('/datasources/')),
      );
      for (final import in imports) {
        violations.add('$path: $import');
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'domain/application usecases must depend on domain contracts',
    );
  });
}
