import 'dart:typed_data';

import 'package:silent/metadata.dart';

import 'package:primitives/primitives.dart';
import 'package:secrets/metadata_backup.dart';
import 'package:secrets/secrets.dart'
    show Secrets, UseSecretFailure, WalletRegistrationNotFoundFailure;
import 'package:secrets/storage.dart' show SecretsInventory;

import '../domain/backup_metadata_failure.dart';
import '../domain/entities/backup_content.dart';
import '../domain/entities/backup_inventory.dart';
import '../domain/entities/drive_restore_scope.dart';
import '../domain/ports/backup_secrets_port.dart';

/// The Secrets side of a metadata backup, over the foreground inventory.
final class MetadataBackupSecrets implements BackupSecretsPort {
  final SecretsInventory _inventory;

  final Secrets _secrets;

  final SilentMetadata? _silent;

  const MetadataBackupSecrets(this._inventory, this._secrets, {this._silent});

  @override
  Future<Result<BackupSilentAccount?, BackupMetadataFailure>> silentAccount(
    BackupSessionRef session,
    BackupGroup group,
  ) async {
    final silent = _silent;
    if (silent == null) return const Ok(null);
    final parent = Fingerprint.tryParse(group.secretReference ?? '');
    if (_handle(session) == null || parent == null || !session.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    return switch (await silent.capture(
      network: group.network,
      parent: parent,
      current: () => session.isCurrent,
    )) {
      Ok(value: final account?) => Ok(
        BackupSilentAccount(
          address: account.address,
          origin: account.origin,
          birthdayHeight: account.birthdayHeight,
        ),
      ),
      Ok() => const Ok(null),
      Err() => const Err(BackupMetadataNotReadyFailure()),
    };
  }

  @override
  Future<Result<BackupSessionRef, BackupMetadataFailure>> session({
    BackupSession? expected,
  }) async {
    if (expected != null) {
      return expected.isCurrentFor(_inventory)
          ? Ok(_SecretsSession(expected))
          : const Err(BackupMetadataScopeChangedFailure());
    }
    return switch (await _inventory.backupSession()) {
      Ok(:final value) => Ok(_SecretsSession(value)),
      Err() => const Err(BackupMetadataNotReadyFailure()),
    };
  }

  @override
  Future<Result<BackupDerivation, BackupMetadataFailure>> reserveMetadataPath(
    BackupSessionRef session,
    BackupGroup group,
  ) async {
    final handle = _handle(session);
    final fingerprint = Fingerprint.tryParse(group.secretReference ?? '');
    if (handle == null || fingerprint == null || !session.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    return switch (await _inventory.reserveBackupDerivation(
      session: handle,
      parent: fingerprint,
      metadata: true,
    )) {
      Ok(:final value) => Ok(
        BackupDerivation(
          path: value.path,
          application: value.application,
          status: value.status,
          alias: value.alias,
        ),
      ),
      Err() => const Err(BackupMetadataUnexpectedFailure()),
    };
  }

  @override
  Future<Result<Uint8List, BackupMetadataFailure>> seal(
    BackupSessionRef session,
    BackupGroup group,
    Uint8List plaintext,
    BackupDerivation reservation,
  ) async {
    final handle = _handle(session);
    final fingerprint = Fingerprint.tryParse(group.secretReference ?? '');
    if (handle == null || fingerprint == null) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    return switch (await _inventory.sealMetadataBackup(
      session: handle,
      secrets: _secrets,
      fingerprint: fingerprint,
      reservation: RecordedDerivation(
        path: reservation.path,
        parentFingerprint: fingerprint.hex,
        application: reservation.application,
        status: reservation.status,
        alias: reservation.alias,
      ),
      plaintext: plaintext,
    )) {
      Ok(:final value) => Ok(value),
      Err() => const Err(BackupMetadataNotReadyFailure()),
    };
  }

  @override
  Future<
    Result<
      ({List<OpenedBackup?> entries, bool incomplete}),
      BackupMetadataFailure
    >
  >
  open(
    BackupSessionRef session,
    List<Uint8List> envelopes,
    Set<String> parents,
  ) async {
    final handle = _handle(session);
    if (handle == null) return const Err(BackupMetadataScopeChangedFailure());
    return switch (await _inventory.openMetadataBackups(
      session: handle,
      secrets: _secrets,
      envelopes: envelopes,
      candidates: parents.map(Fingerprint.tryParse).nonNulls.toSet(),
    )) {
      Ok(:final value) => Ok((
        entries: [
          for (final entry in value.entries)
            entry == null
                ? null
                : (plaintext: entry.plaintext, parent: entry.fingerprint.hex),
        ],
        incomplete: value.incomplete,
      )),
      Err() => const Err(BackupMetadataNotReadyFailure()),
    };
  }

  @override
  Future<Result<List<BackupDerivation>, BackupMetadataFailure>> derivations(
    BackupSessionRef session,
    BackupGroup group,
  ) async {
    final parent = group.secretReference;
    if (parent == null) return const Ok([]);
    return switch (await _inventory.listDerivations()) {
      Ok(:final value) => Ok([
        for (final record in value)
          if (record.parentFingerprint == parent)
            BackupDerivation(
              path: record.path,
              application: record.application,
              status: record.status,
              alias: record.alias,
            ),
      ]),
      Err() => const Err(BackupMetadataUnexpectedFailure()),
    };
  }

  @override
  Future<Result<SecretsRestoreReport, BackupMetadataFailure>> restore(
    BackupSessionRef session,
    BackupGroup group,
    BackupContent content,
  ) async {
    final handle = _handle(session);
    if (handle == null || !session.isCurrent) {
      return const Err(BackupMetadataScopeChangedFailure());
    }
    // Only the accounts this group already owns on this phone: a backup
    // authenticated for one group never edits another group's wallet.
    // Compared without checksums: the same descriptor may carry either.
    (String, String) key(BackupWallet wallet) => (
      canonicalDescriptor(wallet.externalDescriptor),
      canonicalDescriptor(wallet.internalDescriptor),
    );
    final own = {for (final wallet in group.wallets) key(wallet)};
    final candidates = [
      for (final wallet in content.wallets)
        if (own.contains(key(wallet))) wallet,
    ];
    // Resolve every match before the first write: an ambiguous one is
    // refused as a whole.
    for (final wallet in candidates) {
      final match = await _inventory.matchPublicWallet(
        session: handle,
        network: wallet.network,
        external: wallet.externalDescriptor,
        internal: wallet.internalDescriptor,
      );
      if (match case Err(:final failure)
          when failure is! WalletRegistrationNotFoundFailure) {
        return const Err(BackupMetadataIncompatibleFailure());
      }
    }
    BackupMetadataFailure? interrupted() =>
        session is DriveRestoreScope ? session.failure : null;
    var completed = false;
    if (content.silentAccount case final account?) {
      final parent = Fingerprint.tryParse(group.secretReference ?? '');
      final silent = _silent;
      if (parent == null ||
          silent == null ||
          !session.isCurrent ||
          candidates.isEmpty) {
        return const Err(BackupMetadataIncompatibleFailure());
      }
      final recovered = await silent.restore(
        network: group.network,
        parent: parent,
        current: () => session.isCurrent,
        account: (
          address: account.address,
          origin: account.origin,
          birthdayHeight: account.birthdayHeight,
        ),
      );
      if (recovered case Err()) {
        return const Err(BackupMetadataIncompatibleFailure());
      }
      completed = true;
    }
    var matched = 0;
    var labels = 0;
    var birthdays = 0;
    var unmatched = 0;
    BackupMetadataFailure? writeFailure;
    for (final wallet in candidates) {
      if (interrupted() != null) break;
      final applied = await _inventory.restorePublicWalletProperties(
        session: handle,
        network: wallet.network,
        external: wallet.externalDescriptor,
        internal: wallet.internalDescriptor,
        label: wallet.label,
        birthday: wallet.birthday,
        admission: session is DriveRestoreScope
            ? () => session.isCurrent
            : null,
      );
      switch (applied) {
        case Ok(:final value):
          matched++;
          completed = true;
          if (value.label) labels++;
          if (value.birthday) birthdays++;
        case Err(failure: WalletRegistrationNotFoundFailure()):
          unmatched++;
        case Err() when interrupted() != null:
          break;
        case Err():
          writeFailure = const BackupMetadataUnexpectedFailure();
      }
      if (writeFailure != null) break;
    }

    var added = 0;
    var updated = 0;
    var refused = false;
    final parent = group.secretReference;
    if (writeFailure == null &&
        interrupted() == null &&
        parent != null &&
        content.derivations.isNotEmpty) {
      final fingerprint = Fingerprint.tryParse(parent);
      if (fingerprint == null) {
        writeFailure = const BackupMetadataUnexpectedFailure();
      } else {
        final merged = await _inventory.mergeDerivationArchive(
          session: handle,
          parent: fingerprint,
          admission: session is DriveRestoreScope
              ? () => session.isCurrent
              : null,
          records: [
            for (final record in content.derivations)
              RecordedDerivation(
                path: record.path,
                parentFingerprint: fingerprint.hex,
                application: record.application,
                status: record.status,
                alias: record.alias,
              ),
          ],
        );
        switch (merged) {
          case Ok(:final value):
            added = value.added;
            updated = value.updated;
            completed = true;
          case Err(failure: UseSecretFailure()):
            refused = true;
          case Err() when interrupted() != null:
            break;
          case Err():
            writeFailure = const BackupMetadataUnexpectedFailure();
        }
      }
    }
    final interruption = interrupted() ?? writeFailure;
    if (interruption != null && !completed) return Err(interruption);
    return Ok(
      SecretsRestoreReport(
        walletsMatched: matched,
        walletsUnmatched: unmatched,
        walletLabelsApplied: labels,
        walletBirthdaysApplied: birthdays,
        derivationsAdded: added,
        derivationsUpdated: updated,
        derivationsRefused: refused,
        interruption: interruption,
      ),
    );
  }
}

BackupSession? _handle(BackupSessionRef session) {
  final secrets = session is DriveRestoreScope ? session.secrets : session;
  return secrets is _SecretsSession ? secrets._session : null;
}

final class _SecretsSession implements BackupSessionRef {
  final BackupSession _session;

  const _SecretsSession(this._session);

  @override
  String get view => _session.view;

  @override
  bool get isCurrent => _session.isCurrent;
}
