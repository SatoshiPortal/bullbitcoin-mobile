import 'package:labels/backup.dart';
import 'package:primitives/primitives.dart';

/// A public descriptor without its checksum: the form in which two copies of
/// one descriptor are compared.
String canonicalDescriptor(String descriptor) =>
    descriptor.trim().split('#').first;

/// One public Bitcoin account, identified by its network and two public
/// descriptors. The wallet identifier of the machine that wrote it is not
/// part of the identity: restoring matches on this public material only.
final class BackupWallet {
  /// The identifier on the machine that holds this description. Only a hint to
  /// attribute records: a restore maps it to the local wallet the public
  /// descriptors match.
  final String walletId;
  final BitcoinNetwork network;
  final ScriptType scriptType;
  final String externalDescriptor;
  final String internalDescriptor;
  final String? label;
  final DateTime? birthday;
  final bool watchOnly;

  const BackupWallet({
    required this.walletId,
    required this.network,
    required this.scriptType,
    required this.externalDescriptor,
    required this.internalDescriptor,
    required this.watchOnly,
    this.label,
    this.birthday,
  });
}

/// One recorded BIP85 child: path, application, status and alias only. The
/// derived material is never part of a backup.
final class BackupDerivation {
  final String path;
  final String application;
  final String status;
  final String? alias;

  const BackupDerivation({
    required this.path,
    required this.application,
    required this.status,
    this.alias,
  });
}

/// Public recovery information for the seed's Silent Payments account.
final class BackupSilentAccount {
  final String address;
  final int scanFloor;

  const BackupSilentAccount({required this.address, required this.scanFloor});
}

/// SHRINCS signing state carried for Post-Apocalypse recovery.
final class BackupHashcoverState {
  /// SHRINCS public key (96 lowercase hex characters).
  final String key;

  /// Next unused counter (0..65536); a value equal to the wallet's capacity means all used.
  final int nextCounter;

  /// Active stateful-signing phone ID (32 lowercase hex characters).
  final String holder;

  const BackupHashcoverState({
    required this.key,
    required this.nextCounter,
    required this.holder,
  });

  @override
  bool operator ==(Object other) =>
      other is BackupHashcoverState &&
      other.key == key &&
      other.nextCounter == nextCounter &&
      other.holder == holder;

  @override
  int get hashCode => Object.hash(key, nextCounter, holder);
}

/// Everything one group writes: labels and freezes, its public accounts and
/// its BIP85 registry.
final class BackupContent {
  final LabelsSnapshot labels;
  final List<BackupWallet> wallets;
  final List<BackupDerivation> derivations;
  final BackupSilentAccount? silentAccount;
  final BackupHashcoverState? hashcover;

  /// Free-text fields left out because they looked like secret material. The
  /// count only: what they said is never kept.
  final int excluded;

  BackupContent({
    required this.labels,
    required List<BackupWallet> wallets,
    required List<BackupDerivation> derivations,
    this.silentAccount,
    this.hashcover,
    this.excluded = 0,
  }) : wallets = List.unmodifiable(wallets),
       derivations = List.unmodifiable(derivations);
}
