import 'dart:convert';
import 'dart:typed_data';

import 'package:backup_metadata/src/data/seed_backup_metadata_codec.dart';
import 'package:backup_metadata/src/domain/entities/backup_content.dart';
import 'package:backup_metadata/src/domain/entities/backup_inventory.dart';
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
      silentAccount: const BackupSilentAccount(address: address, scanFloor: 0),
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
      expect(vendor['v'], 4);
      expect(vendor['silent'], {'address': address, 'scan_floor': 0});
      expect(jsonEncode(json), isNot(contains('scan_key')));
      final decoded = codec.decode(group, value.plaintext);
      expect(decoded, isA<Ok>());
      if (decoded case Ok(value: final restored?)) {
        expect(restored.silentAccount?.address, address);
        expect(restored.silentAccount?.scanFloor, 0);
        expect(restored.wallets, hasLength(1));
      }
    }
  });
}
