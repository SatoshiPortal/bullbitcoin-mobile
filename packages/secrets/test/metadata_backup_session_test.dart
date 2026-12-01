import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/src/crypto/backups/backups.dart'
    show MetadataBackupCrypto;
import 'package:secrets/src/crypto/derivers/derivers.dart';
import 'package:secrets/testing.dart';

import 'support/open_inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'view members open a batch; passphrases and sessions stay distinct',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'metadata-backup-',
      );
      final opened = await openFreshInventory(directory);
      final inventory = opened.inventory;
      final secrets = Secrets(
        scratchDirectory: () async => directory.path,
        authority: opened.authority,
      );
      try {
        const words = [
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'abandon',
          'about',
        ];
        final first = valueOf(
          await secrets.import(words: words, language: Language.english),
        );
        final other = valueOf(
          await secrets.import(
            words: words,
            language: Language.english,
            passphrase: 'test-only',
          ),
        );
        final session = valueOf(await inventory.backupSession());
        final plaintext = Uint8List.fromList(utf8.encode('hello'));

        // The same secret, held by a view member, so the reservation below is
        // genuine: the refusal must come from the missing membership.
        valueOf(
          await inventory.registerWallet(localWallet('other', other.id.hex)),
        );
        final otherReservation = valueOf(
          await inventory.reserveBackupDerivation(
            session: session,
            parent: other.id,
            metadata: true,
          ),
        );
        expect(
          await inventory.sealMetadataBackup(
            session: session,
            secrets: secrets,
            fingerprint: first.id,
            reservation: otherReservation,
            plaintext: plaintext,
          ),
          isA<Err>(),
          reason: 'stored secrets outside this view are not eligible',
        );
        valueOf(
          await inventory.registerWallet(localWallet('first', first.id.hex)),
        );
        final reservation = valueOf(
          await inventory.reserveBackupDerivation(
            session: session,
            parent: first.id,
            metadata: true,
          ),
        );
        final encrypted = valueOf(
          await inventory.sealMetadataBackup(
            session: session,
            secrets: secrets,
            fingerprint: first.id,
            reservation: reservation,
            plaintext: plaintext,
          ),
        );
        expect(
          MetadataBackupCrypto().parse(encrypted)?.path,
          reservation.path,
          reason: 'the envelope is sealed under the reservation it names',
        );
        final wrong = valueOf(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [encrypted],
            candidates: {other.id},
          ),
        );
        expect(wrong.entries, [null]);
        final result = valueOf(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [
              Uint8List.fromList([1, 2]),
              encrypted,
            ],
          ),
        );
        expect(result.entries[0], isNull);
        expect(result.entries[1]?.fingerprint, first.id);
        expect(result.entries[1]?.plaintext, plaintext);

        final rawSeed = Uint8List.fromList(List<int>.filled(64, 7));
        final rawFingerprint = Deriver.fingerprint.fingerprint(rawSeed);
        final storage = FakeSecureStoragePlatform(
          entries: {
            'seed_${first.id.hex}': 'unreadable',
            'seed_${rawFingerprint.hex}': jsonEncode({
              'bytes': rawSeed,
              'runtimeType': 'bytes',
            }),
          },
        ).install();
        valueOf(
          await inventory.registerWallet(
            localWallet('raw', rawFingerprint.hex),
          ),
        );
        final rawReservation = valueOf(
          await inventory.reserveBackupDerivation(
            session: session,
            parent: rawFingerprint,
            metadata: true,
          ),
        );
        final readsBeforeInvalid = storage.reads;
        final invalid = valueOf(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [
              Uint8List.fromList([1, 2]),
            ],
          ),
        );
        expect(invalid.entries, [null]);
        expect(storage.reads, readsBeforeInvalid);
        expect(
          await inventory.sealMetadataBackup(
            session: session,
            secrets: secrets,
            fingerprint: rawFingerprint,
            reservation: rawReservation,
            plaintext: Uint8List(3145656),
          ),
          isA<Err>(),
        );
        expect(storage.reads, readsBeforeInvalid);
        final rawEnvelope = valueOf(
          await inventory.sealMetadataBackup(
            session: session,
            secrets: secrets,
            fingerprint: rawFingerprint,
            reservation: rawReservation,
            plaintext: plaintext,
          ),
        );
        final partial = valueOf(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [encrypted, rawEnvelope],
            candidates: {first.id, rawFingerprint},
          ),
        );
        expect(partial.entries[0], isNull);
        expect(partial.entries[1]?.fingerprint, rawFingerprint);
        expect(partial.entries[1]?.plaintext, plaintext);
        expect(partial.incomplete, isTrue);
        final complete = valueOf(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [rawEnvelope],
            candidates: {first.id, rawFingerprint},
          ),
        );
        expect(complete.entries.single?.fingerprint, rawFingerprint);
        expect(complete.incomplete, isFalse);
        final readsBeforeOpen = storage.reads;
        final rawOpened = valueOf(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [rawEnvelope],
            candidates: {rawFingerprint},
          ),
        );
        expect(rawOpened.entries.single?.fingerprint, rawFingerprint);
        expect(rawOpened.entries.single?.plaintext, plaintext);
        expect(storage.reads - readsBeforeOpen, 1);

        await inventory.lock();
        valueOf(await inventory.resumeUnprotected());
        expect(
          await inventory.openMetadataBackups(
            session: session,
            secrets: secrets,
            envelopes: [encrypted],
          ),
          isA<Err>(),
        );
        expect(
          await inventory.sealMetadataBackup(
            session: session,
            secrets: secrets,
            fingerprint: first.id,
            reservation: reservation,
            plaintext: plaintext,
          ),
          isA<Err>(),
        );
      } finally {
        await inventory.close();
        await opened.admission.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('a seal refuses a path this inventory never reserved', () async {
    final directory = await Directory.systemTemp.createTemp(
      'metadata-reservation-',
    );
    final opened = await openFreshInventory(directory);
    final inventory = opened.inventory;
    final secrets = Secrets(
      scratchDirectory: () async => directory.path,
      authority: opened.authority,
    );
    try {
      const words = [
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'abandon',
        'about',
      ];
      final secret = valueOf(
        await secrets.import(words: words, language: Language.english),
      );
      valueOf(
        await inventory.registerWallet(localWallet('first', secret.id.hex)),
      );
      final session = valueOf(await inventory.backupSession());
      final plaintext = Uint8List.fromList(utf8.encode('hello'));
      RecordedDerivation record(String path, String application) =>
          RecordedDerivation(
            path: path,
            parentFingerprint: secret.id.hex,
            application: application,
            status: 'active',
            alias: null,
          );

      // Never reserved, and reserved for the money branch instead.
      for (final candidate in [
        record("1608'/1'/5'", 'backup_data'),
        valueOf(
          await inventory.reserveBackupDerivation(
            session: session,
            parent: secret.id,
            metadata: false,
          ),
        ),
      ]) {
        expect(
          await inventory.sealMetadataBackup(
            session: session,
            secrets: secrets,
            fingerprint: secret.id,
            reservation: candidate,
            plaintext: plaintext,
          ),
          isA<Err>(),
          reason: candidate.path,
        );
      }

      final reservation = valueOf(
        await inventory.reserveBackupDerivation(
          session: session,
          parent: secret.id,
          metadata: true,
        ),
      );
      final envelope = valueOf(
        await inventory.sealMetadataBackup(
          session: session,
          secrets: secrets,
          fingerprint: secret.id,
          reservation: reservation,
          plaintext: plaintext,
        ),
      );
      expect(MetadataBackupCrypto().parse(envelope)?.path, reservation.path);
      valueOf(await inventory.setDerivationActive(reservation, active: false));
      expect(
        await inventory.sealMetadataBackup(
          session: session,
          secrets: secrets,
          fingerprint: secret.id,
          reservation: reservation,
          plaintext: plaintext,
        ),
        isA<Err>(),
        reason:
            'a captured reservation cannot authorize a seal after revocation',
      );
      expect(
        valueOf(await inventory.listDerivations()).map((d) => d.application),
        contains('backup_data'),
      );
    } finally {
      await inventory.close();
      await opened.admission.close();
      await directory.delete(recursive: true);
    }
  });
}
