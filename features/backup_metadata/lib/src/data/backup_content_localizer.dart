import 'package:labels/backup.dart';

import '../domain/entities/backup_content.dart';
import '../domain/entities/backup_inventory.dart';

/// Rewrites the wallet identifiers a backup carries into the identifiers of
/// this phone.
///
/// An identifier is only a hint of the machine that wrote the file; the
/// public descriptors are the identity. Each archived account is paired with
/// the local account of [group] whose two descriptors are equal (checksums
/// aside), and every record attributed to the archived identifier is moved to
/// the local one. Never hand Labels an unmatched Bitcoin account id: it may
/// name an unrelated local wallet. Liquid identifiers in the authenticated
/// vendor section can be reused only within the recovered seed/network group:
/// the app's provisioned Liquid IDs are stable across installations.
BackupContent localizeContent(BackupGroup group, BackupContent content) =>
    _localize(group, content, requireDescriptors: false).content;

({BackupContent content, int unmatchedAccounts}) localizeDriveContent(
  BackupGroup group,
  BackupContent content,
) => _localize(group, content, requireDescriptors: true);

({BackupContent content, int unmatchedAccounts}) _localize(
  BackupGroup group,
  BackupContent content, {
  required bool requireDescriptors,
}) {
  (String, String) key(BackupWallet wallet) => (
    canonicalDescriptor(wallet.externalDescriptor),
    canonicalDescriptor(wallet.internalDescriptor),
  );
  final local = {for (final wallet in group.wallets) key(wallet): wallet};
  final renamed = <String, String>{};
  final wallets = <BackupWallet>[];
  final unmatched = <(BackupLabelChain, String)>{};
  for (final archived in content.wallets) {
    final match = local[key(archived)];
    if (match == null) {
      unmatched.add((BackupLabelChain.bitcoin, archived.walletId));
      continue;
    }
    renamed[archived.walletId] = match.walletId;
    wallets.add(
      BackupWallet(
        walletId: match.walletId,
        network: archived.network,
        scriptType: archived.scriptType,
        externalDescriptor: archived.externalDescriptor,
        internalDescriptor: archived.internalDescriptor,
        watchOnly: archived.watchOnly,
        label: archived.label,
        birthday: archived.birthday,
      ),
    );
  }
  final records = <BackupLabelRecord>[];
  var skipped = content.labels.skippedCount;
  for (final record in content.labels.records) {
    final remote = record.walletId;
    if (remote == null) {
      if (requireDescriptors) {
        skipped++;
      } else {
        records.add(record);
      }
    } else if (!requireDescriptors && record.chain == BackupLabelChain.liquid) {
      records.add(record);
    } else if ((switch (record.chain) {
          BackupLabelChain.bitcoin => renamed[remote],
          BackupLabelChain.liquid =>
            group.liquidWalletIds.contains(remote) ? remote : null,
        })
        case final id?) {
      records.add(
        BackupLabelRecord(
          chain: record.chain,
          type: record.type,
          ref: record.ref,
          label: record.label,
          origin: record.origin,
          spendable: record.spendable,
          walletId: id,
        ),
      );
    } else {
      unmatched.add((record.chain, remote));
    }
  }
  return (
    unmatchedAccounts: unmatched.length,
    content: BackupContent(
      labels: LabelsSnapshot(
        records: records,
        unattributedCount: content.labels.unattributedCount,
        skippedCount: skipped,
      ),
      wallets: wallets,
      derivations: content.derivations,
      silentAccount: content.silentAccount,
      excluded: content.excluded,
    ),
  );
}
