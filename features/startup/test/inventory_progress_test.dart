import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart'
    show DatabaseFileProblem, DatabaseFileUnavailable;
import 'package:startup/startup.dart';

void main() {
  test('inventory exception reports failure before propagating', () async {
    final events = <String>[];
    await expectLater(
      admitInventory<Object, Object>(
        prepare: () async => Ok(Object()),
        openInventory: (_) async => throw StateError('fixture'),
        release: (_) async => events.add('release'),
        onAttempt: () => events.add('attempt'),
        onFailed: () => events.add('failed'),
      ),
      throwsStateError,
    );
    expect(events, ['attempt', 'release', 'failed']);
  });

  testWidgets('inventory failure retry resets the replaced progress root', (
    tester,
  ) async {
    final controller = StartupProgressController(mount: (_) {});
    controller.showPreparing();
    var openings = 0;
    final admission = admitInventory<Object, Object>(
      prepare: () async => Ok(Object()),
      openInventory: (_) async => ++openings == 1
          ? const Err(DatabaseFileUnavailable(DatabaseFileProblem.contended))
          : Ok(Object()),
      release: (_) async {},
      retryStorage: (_) async {},
      onAttempt: controller.inventoryAttempt,
      onFailed: controller.inventoryFailed,
      onOpened: controller.inventoryOpened,
    );
    // Contention is waited for before the inventory is opened again.
    await tester.pump(const Duration(seconds: 1));
    expect(await admission, isA<Ok>());
    var finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump();
    expect(finished, isTrue);
    controller.close();
  });

  test('inventory observation follows the successful admitted pair', () async {
    final order = <String>[];
    final admission = Object();
    final inventory = Object();
    final result = await admitInventory<Object, Object>(
      prepare: () async {
        order.add('prepare');
        return Ok(admission);
      },
      openInventory: (value) async {
        expect(value, same(admission));
        order.add('open');
        return Ok(inventory);
      },
      release: (_) async => fail('successful admission must remain open'),
      onOpened: () {
        order.add('observed');
        throw StateError('observer failure');
      },
    );
    expect(result, isA<Ok>());
    expect(order, ['prepare', 'open', 'observed']);
    expect((result as Ok).value.inventory, same(inventory));
  });

  test('failed storage is not observed as an open inventory', () async {
    var observed = false;
    final result = await admitInventory<Object, Object>(
      prepare: () async => const Err(LegacyImportUnavailable()),
      openInventory: (_) async => fail('not admitted'),
      release: (_) async => fail('not admitted'),
      onOpened: () => observed = true,
    );
    expect(result, isA<Err>());
    expect(observed, isFalse);
  });
}
