import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/bip85.dart';
import 'package:secrets/metadata_backup.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';

import 'support/open_inventory.dart';

/// The registry publishes one data-free signal after a derivation row commits.
/// It never fires for a rollback, and the metadata backup's own reservation is
/// left out so archiving cannot schedule an extra run after an upload.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late SecretsInventory inventory;
  late RuntimeAdmission admission;
  late Secrets secrets;
  late Fingerprint parent;
  late Bip85Derivations derivations;
  late List<void> events;

  setUp(() async {
    directory = await vaultTestDirectory('derivation-signal-');
    final opened = await openFreshInventory(directory);
    inventory = opened.inventory;
    admission = opened.admission;
    secrets = Secrets(
      authority: opened.authority,
      scratchDirectory: () async => directory.path,
    );
    parent = valueOf(await secrets.generate()).id;
    valueOf(await inventory.registerWallet(localWallet('parent', parent.hex)));
    derivations = inventory.bip85(secrets);
    events = [];
    final subscription = derivations.changes.listen((_) => events.add(null));
    addTearDown(subscription.cancel);
  });

  tearDown(() async {
    await inventory.close();
    await admission.close();
    await directory.delete(recursive: true);
  });

  test('a reservation publishes only once its row is committed', () async {
    final committed = <int>[];
    final subscription = derivations.changes.listen((_) async {
      committed.add(valueOf(await inventory.listDerivations()).length);
    });
    addTearDown(subscription.cancel);

    final derivation = valueOf(
      await derivations.deriveNextHex(parent: parent, length: 16),
    );
    await pumpEventQueue();
    expect(derivation.index, 0);
    expect(committed, [1]);
    expect(events, hasLength(1));
  });

  test('the money reservation emits, the metadata one stays quiet', () async {
    final session = valueOf(await inventory.backupSession());
    valueOf(
      await inventory.reserveBackupDerivation(
        session: session,
        parent: parent,
        metadata: false,
      ),
    );
    await pumpEventQueue();
    expect(events, hasLength(1));

    valueOf(
      await inventory.reserveBackupDerivation(
        session: session,
        parent: parent,
        metadata: true,
      ),
    );
    await pumpEventQueue();
    expect(
      events,
      hasLength(1),
      reason: 'the archive records its own reservation in the file',
    );
    expect(valueOf(await inventory.listDerivations()), hasLength(2));
  });

  test('a rolled-back reservation publishes nothing', () async {
    expect(
      await inventory.reserveHexDerivation(
        parent: Fingerprint('89abcdef'),
        length: 16,
      ),
      isA<Err>(),
    );
    await pumpEventQueue();
    expect(events, isEmpty);
    expect(valueOf(await inventory.listDerivations()), isEmpty);
  });

  test('a merge publishes only when it changes a row', () async {
    final session = valueOf(await inventory.backupSession());
    final record = RecordedDerivation(
      path: "1608'/0'/3'",
      parentFingerprint: parent.hex,
      application: 'backup_money',
      status: 'active',
      alias: null,
    );
    valueOf(
      await inventory.mergeDerivationArchive(
        session: session,
        parent: parent,
        records: [record],
      ),
    );
    await pumpEventQueue();
    expect(events, hasLength(1));

    valueOf(
      await inventory.mergeDerivationArchive(
        session: session,
        parent: parent,
        records: [record],
      ),
    );
    await pumpEventQueue();
    expect(
      events,
      hasLength(1),
      reason: 'an unchanged archive changes nothing',
    );
  });

  test('a rename and a status change each publish', () async {
    final derivation = valueOf(
      await derivations.deriveNextHex(parent: parent, length: 16),
    );
    await pumpEventQueue();
    expect(events, hasLength(1));

    valueOf(await derivations.rename(derivation, 'savings'));
    await pumpEventQueue();
    expect(events, hasLength(2));

    valueOf(await derivations.setActive(derivation, active: false));
    await pumpEventQueue();
    expect(events, hasLength(3));
  });
}
