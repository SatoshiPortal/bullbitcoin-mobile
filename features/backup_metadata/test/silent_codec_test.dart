import 'dart:convert';
import 'dart:typed_data';

import 'package:backup_metadata/src/data/seed_backup_metadata_codec.dart';
import 'package:backup_metadata/src/domain/backup_metadata_failure.dart';
import 'package:backup_metadata/src/domain/entities/backup_content.dart';
import 'package:backup_metadata/src/domain/entities/backup_inventory.dart';
import 'package:backup_metadata/src/domain/repositories/backup_metadata_codec.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

void main() {
  test('public Silent account round-trips without a descriptor', () async {
    const address =
        'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
    const wallet = BackupWallet(
      walletId: 'wallet',
      network: BitcoinNetwork.testnet,
      scriptType: ScriptType.bip84,
      externalDescriptor: 'wpkh(public/0/*)',
      internalDescriptor: 'wpkh(public/1/*)',
      watchOnly: false,
    );
    final group = BackupGroup(
      id: 'group',
      displayName: 'group',
      network: BitcoinNetwork.testnet,
      bitcoinWalletIds: const ['wallet'],
      liquidWalletIds: const [],
      bitcoinPublicDescriptors: const ['wpkh(public/0/*)', 'wpkh(public/1/*)'],
      seedBackupVerified: true,
      wallets: const [wallet],
      secretReference: '12345678',
    );
    final content = BackupContent(
      labels: LabelsSnapshot(
        records: const [],
        unattributedCount: 0,
        skippedCount: 0,
      ),
      wallets: const [wallet],
      derivations: const [],
      silentAccount: const BackupSilentAccount(
        address: address,
        origin: '[12345678/352h/1h/0h]',
      ),
    );
    const codec = SeedBackupMetadataCodec();
    final prepared = await codec.prepare(group, content);
    expect(prepared, isA<Ok>());
    if (prepared case Ok(:final value)) {
      final length = ByteData.sublistView(value.plaintext).getUint32(0);
      final json = jsonDecode(
        utf8.decode(value.plaintext.sublist(4, length + 4)),
      ) as Map<String, dynamic>;
      final vendor = (json['proprietary'] as Map)['bull'] as Map;
      expect(vendor['v'], 5);
      expect(vendor['silent'], {
        'address': address,
        'origin': '[12345678/352h/1h/0h]',
      });
      expect(jsonEncode(json), isNot(contains('scan_key')));
      final decoded = codec.decode(group, value.plaintext);
      expect(decoded, isA<Ok>());
      if (decoded case Ok(value: final restored?)) {
        expect(restored.silentAccount?.address, address);
        expect(restored.silentAccount?.origin, '[12345678/352h/1h/0h]');
        expect(restored.silentAccount?.birthdayHeight, isNull);
        expect(restored.wallets, hasLength(1));
      }
    }
  });

  group('derivation path', () {
    const address =
        'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
    const origin = '[12345678/352h/1h/0h]';
    const wallet = BackupWallet(
      walletId: 'wallet',
      network: BitcoinNetwork.testnet,
      scriptType: ScriptType.bip84,
      externalDescriptor: 'wpkh(public/0/*)',
      internalDescriptor: 'wpkh(public/1/*)',
      watchOnly: false,
    );
    final group = BackupGroup(
      id: 'group',
      displayName: 'group',
      network: BitcoinNetwork.testnet,
      bitcoinWalletIds: const ['wallet'],
      liquidWalletIds: const [],
      bitcoinPublicDescriptors: const ['wpkh(public/0/*)', 'wpkh(public/1/*)'],
      seedBackupVerified: true,
      wallets: const [wallet],
      secretReference: '12345678',
    );
    const codec = SeedBackupMetadataCodec();

    Future<Result<PreparedBackup, BackupMetadataFailure>> prepare(
      BackupSilentAccount account,
    ) => codec.prepare(
      group,
      BackupContent(
        labels: LabelsSnapshot(
          records: const [],
          unattributedCount: 0,
          skippedCount: 0,
        ),
        wallets: const [wallet],
        derivations: const [],
        silentAccount: account,
      ),
    );

    Future<Uint8List> plaintextOf(BackupSilentAccount account) async =>
        switch (await prepare(account)) {
          Ok(:final value) => value.plaintext,
          Err(:final failure) => fail('${failure.runtimeType}'),
        };

    BackupSilentAccount? silentOf(
      Result<BackupContent?, BackupMetadataFailure> read,
    ) => switch (read) {
      Ok(:final value) => value?.silentAccount,
      Err(:final failure) => fail('${failure.runtimeType}'),
    };

    Map<String, dynamic> document(Uint8List frame) {
      final length = ByteData.sublistView(frame).getUint32(0);
      return jsonDecode(utf8.decode(frame.sublist(4, 4 + length)))
          as Map<String, dynamic>;
    }

    Uint8List frame(Map<String, dynamic> document) {
      final bytes = utf8.encode(jsonEncode(document));
      var size = 256;
      while (size < bytes.length + 4) {
        size *= 2;
      }
      final framed = Uint8List(size)..setRange(4, bytes.length + 4, bytes);
      ByteData.sublistView(framed).setUint32(0, bytes.length);
      return framed;
    }

    /// The current document, edited before it is read back.
    Future<Result<BackupContent?, BackupMetadataFailure>> readEdited(
      void Function(Map<dynamic, dynamic> vendor, Map<dynamic, dynamic> silent)
      change,
    ) async {
      final json = document(
        await plaintextOf(
          const BackupSilentAccount(
            address: address,
            origin: origin,
            birthdayHeight: 4200000,
          ),
        ),
      );
      final vendor = (json['proprietary'] as Map)['bull'] as Map;
      change(vendor, vendor['silent'] as Map);
      return codec.decode(group, frame(json));
    }

    test('the path and the birthday are written as version 5', () async {
      final plaintext = await plaintextOf(
        const BackupSilentAccount(
          address: address,
          origin: origin,
          birthdayHeight: 4200000,
        ),
      );
      final vendor = (document(plaintext)['proprietary'] as Map)['bull'] as Map;
      expect(vendor['v'], 5);
      expect(vendor['silent'], {
        'address': address,
        'origin': origin,
        'birthday_height': 4200000,
      });

      final silent = silentOf(codec.decode(group, plaintext));
      expect(silent?.address, address);
      expect(silent?.origin, origin);
      expect(silent?.birthdayHeight, 4200000);
    });

    test('a wallet with no recorded birthday carries its path alone', () async {
      final plaintext = await plaintextOf(
        const BackupSilentAccount(address: address, origin: origin),
      );
      final vendor = (document(plaintext)['proprietary'] as Map)['bull'] as Map;
      expect(vendor['v'], 5);
      expect(vendor['silent'], {'address': address, 'origin': origin});
      expect(silentOf(codec.decode(group, plaintext))?.birthdayHeight, isNull);
    });

    test('the version 4 record still reads, as an address', () async {
      final read = await readEdited((vendor, silent) {
        vendor['v'] = 4;
        silent
          ..remove('origin')
          ..remove('birthday_height')
          ..['scan_floor'] = 709656;
      });
      final silent = silentOf(read);
      expect(silent?.address, address);
      expect(silent?.origin, isNull);
      // Its floor was a protocol constant, never a birthday.
      expect(silent?.birthdayHeight, isNull);
    });

    test(
      'the writer refuses a missing or malformed path or birthday',
      () async {
        for (final account in const [
          BackupSilentAccount(address: address),
          BackupSilentAccount(address: address, origin: '352h/1h/0h'),
          BackupSilentAccount(address: address, origin: '[1234/352h]'),
          BackupSilentAccount(address: address, origin: '[12345678]'),
          BackupSilentAccount(address: address, origin: '[12345678/352h]xprv'),
          BackupSilentAccount(
            address: address,
            origin: origin,
            birthdayHeight: -1,
          ),
          BackupSilentAccount(
            address: address,
            origin: origin,
            birthdayHeight: 0x100000000,
          ),
        ]) {
          expect(
            await prepare(account),
            isA<Err>(),
            reason: '${account.origin} ${account.birthdayHeight}',
          );
        }
      },
    );

    test('the reader refuses a record that does not fit its version', () async {
      final edits =
          <void Function(Map<dynamic, dynamic>, Map<dynamic, dynamic>)>[
            // The current record under the old version, and the reverse.
            (vendor, _) => vendor['v'] = 4,
            (_, silent) => silent['scan_floor'] = 709656,
            (vendor, silent) {
              vendor['v'] = 4;
              silent['scan_floor'] = 709656;
            },
            (_, silent) => silent.remove('origin'),
            (_, silent) => silent['origin'] = null,
            (_, silent) => silent['origin'] = 'm/352h/1h/0h',
            (_, silent) => silent['birthday_height'] = '4200000',
            (_, silent) => silent['birthday_height'] = -1,
            (_, silent) => silent['scan_key'] = 'not allowed',
            (vendor, _) => vendor['v'] = 6,
            (vendor, _) => vendor.remove('silent'),
          ];
      for (final (index, edit) in edits.indexed) {
        expect(await readEdited(edit), isA<Err>(), reason: 'edit $index');
      }
    });
  });
}
