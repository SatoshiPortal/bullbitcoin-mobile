import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart';
import 'package:secrets/storage.dart';

import 'support/open_inventory.dart';

const _external = "wpkh([01234567/84'/1'/0']tpubMarker/0/*)";
const _internal = "wpkh([01234567/84'/1'/0']tpubMarker/1/*)";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late RuntimeAdmission admission;
  late SecretsInventory inventory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('backup-session-');
    final opened = await openFreshInventory(directory);
    inventory = opened.inventory;
    admission = opened.admission;
  });

  tearDown(() async {
    await inventory.close();
    await admission.close();
    await directory.delete(recursive: true);
  });

  test('a session never survives a lock, even when the view reopens', () async {
    final first = valueOf(await inventory.backupSession());
    valueOf(
      await inventory.registerWallet(
        watchOnlyWallet('wpkh([01234567/84h/1h/0h])'),
      ),
    );
    expect(
      await inventory.matchPublicWallet(
        session: first,
        network: BitcoinNetwork.testnet,
        external: _external,
        internal: _internal,
      ),
      isA<Ok>(),
    );

    await inventory.lock();
    valueOf(await inventory.resumeUnprotected());
    final second = valueOf(await inventory.backupSession());
    expect(second.view, first.view, reason: 'same durable view');
    expect(second.isCurrent, isTrue);
    expect(first.isCurrent, isFalse, reason: 'a new generation');

    for (final result in [
      await inventory.matchPublicWallet(
        session: first,
        network: BitcoinNetwork.testnet,
        external: _external,
        internal: _internal,
      ),
      await inventory.restorePublicWalletProperties(
        session: first,
        network: BitcoinNetwork.testnet,
        external: _external,
        internal: _internal,
        label: 'x',
        birthday: null,
      ),
    ]) {
      expect(result, isA<Err>());
    }
  });

  test(
    'a registry merge refuses a revoked session and writes nothing',
    () async {
      final parent = Fingerprint('01234567');
      valueOf(await inventory.registerWallet(localWallet('one', parent.hex)));
      final session = valueOf(await inventory.backupSession());
      await inventory.lock();
      valueOf(await inventory.resumeUnprotected());
      final merged = await inventory.mergeDerivationArchive(
        session: session,
        parent: parent,
        records: [
          RecordedDerivation(
            path: "128169'/32'/3'",
            parentFingerprint: parent.hex,
            application: 'hex',
            status: 'active',
            alias: null,
          ),
        ],
      );
      expect(merged, isA<Err>());
      expect(valueOf(await inventory.listDerivations()), isEmpty);
    },
  );

  test('a lock during a merge rolls it back', () async {
    final parent = Fingerprint('01234567');
    valueOf(await inventory.registerWallet(localWallet('one', parent.hex)));
    final session = valueOf(await inventory.backupSession());
    final merge = inventory.mergeDerivationArchive(
      session: session,
      parent: parent,
      records: [
        RecordedDerivation(
          path: "128169'/32'/3'",
          parentFingerprint: parent.hex,
          application: 'hex',
          status: 'active',
          alias: null,
        ),
      ],
    );
    final locking = inventory.lock();
    final result = await merge;
    await locking;
    valueOf(await inventory.resumeUnprotected());
    if (result is Ok) {
      // The merge committed before the lock: its result is the true one.
      expect(valueOf(await inventory.listDerivations()), hasLength(1));
    } else {
      expect(valueOf(await inventory.listDerivations()), isEmpty);
    }
  });
}
