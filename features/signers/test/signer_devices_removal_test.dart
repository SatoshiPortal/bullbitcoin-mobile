import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:signers/signers.dart';
import 'package:signers/storage.dart';

/// Removing a wallet's signer-device association, against the real store.
///
/// The wallet deletion calls this only once the deletion is confirmed, so the
/// owner's own contract is what this test pins: an existing row goes, every
/// other wallet's row stays, and removing an absent row succeeds because the
/// wanted state already holds.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('removes one association and tolerates a missing one', () async {
    final directory = await Directory.systemTemp.createTemp('signers-remove-');
    addTearDown(() => directory.delete(recursive: true));
    FakeSecureStoragePlatform().install();
    final file = File('${directory.path}/signers.sqlite');
    final keys = Secrets(
      authority: unlockedSessionAuthority(),
      scratchDirectory: () async => directory.path,
    ).databaseKeys(module: 'signers');
    final participant = signersWalletMetadataImport(file: file, keys: keys);
    final gate = NativeFileGate(File('${directory.path}/gate'));
    final exclusive = await gate.acquire(
      exclusive: true,
      timeout: Duration.zero,
    ) as ExclusiveAdmission;
    try {
      final prepared = await participant.prepare(exclusive, OwnerOrigin.fresh);
      final owner = (prepared as Ok<PreparedOwner, LegacyImportFailure>).value;
      try {
        expect(await owner.initializeFresh(), isA<Ok>());
      } finally {
        expect(await owner.close(), isA<Ok>());
      }
    } finally {
      await exclusive.close();
    }

    final admission = await gate.acquire(
      exclusive: false,
      timeout: Duration.zero,
    ) as RuntimeAdmission;
    try {
      final opened = await SignerDevices.open(
        file: file,
        admission: admission,
        keys: keys,
      );
      final store = (opened as Ok<SignerDevices, SignerDeviceFailure>).value;
      expect(
        await store.write('first', SignerDevice.bitbox02),
        isA<Ok<void, SignerDeviceFailure>>(),
      );
      expect(
        await store.write('second', SignerDevice.ledgerNanoX),
        isA<Ok<void, SignerDeviceFailure>>(),
      );

      expect(await store.remove('first'), isA<Ok<void, SignerDeviceFailure>>());
      expect(await _deviceOf(store, 'first'), isNull);
      expect(await _deviceOf(store, 'second'), SignerDevice.ledgerNanoX);
      // The wanted state already holds, so a second removal is not an error.
      expect(await store.remove('first'), isA<Ok<void, SignerDeviceFailure>>());
    } finally {
      await admission.close();
    }
  });
}

Future<SignerDevice?> _deviceOf(SignerDevices store, String walletId) async =>
    switch (await store.read(walletId)) {
      Ok(:final value) => value,
      Err(:final failure) => throw StateError(
        'Signer device read failed: ${failure.runtimeType}',
      ),
    };
