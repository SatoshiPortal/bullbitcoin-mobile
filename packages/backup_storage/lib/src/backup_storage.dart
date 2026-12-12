import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'backup_storage_failure.dart';

enum BackupDestination { googleDrive, iCloud, folder }

abstract interface class BackupStorage {
  BackupDestination get destination;

  /// Opens the destination grant configured for [scope].
  ///
  /// A scope partitions the grants: one scope's choice never changes or
  /// releases another's. Backends with a single account ignore it.
  ///
  /// An interactive authorization of a backend that asks the user to choose a
  /// location (the folder) leaves that choice pending: the configured grant
  /// keeps working until [commitAuthorization]. Backends that sign in to one
  /// account apply it at once.
  @useResult
  Future<Result<StorageSession, BackupStorageFailure>> authorize({
    required bool interactive,
    String scope = '',
  });

  /// Makes the pending choice identified by [pick] (the
  /// [StorageAccount.pendingPick] of the interactive session) the configured
  /// grant of [scope]. It fails when that choice is no longer the pending one:
  /// a stale or replaced pick is never promoted.
  ///
  /// The previous grant keeps working until [reconcileAuthorization] learns
  /// which one the caller's own record selects, so the caller records its
  /// choice first and reconciles after.
  @useResult
  Future<Result<void, BackupStorageFailure>> commitAuthorization({
    String scope = '',
    required String pick,
  });

  /// Drops the pending choice of [scope] identified by [pick], and only it:
  /// a newer choice is spared. The configured grant is untouched, and the
  /// choice is released unless something else still uses it.
  @useResult
  Future<Result<void, BackupStorageFailure>> discardAuthorization({
    String scope = '',
    required String pick,
  });

  /// Whether the pending choice of [scope] identified by [pick] still exists:
  /// it was not dropped by a reconcile or replaced by a newer choice since it
  /// was made. A choice that is gone can never be confirmed. Backends that keep
  /// no pending choice answer true.
  @useResult
  Future<Result<bool, BackupStorageFailure>> isAuthorizationPending({
    String scope = '',
    required String pick,
  });

  /// Settles what an interruption may have left for [scope], given the
  /// [selectedAccount] (a [StorageAccount.id]) the caller's own record selects,
  /// or null for none: a promotion whose choice the record does not select is
  /// rolled back, and one it selects releases the old grant. A pending choice
  /// that is not among [keepPicks] (the ones the caller's staged records still
  /// refer to) can no longer be confirmed and is dropped. Only trees this
  /// storage recorded are ever released. A no-op for backends that keep no
  /// such state.
  @useResult
  Future<Result<void, BackupStorageFailure>> reconcileAuthorization({
    String scope = '',
    String? selectedAccount,
    Set<String> keepPicks = const {},
  });

  /// Opens a temporary view of a destination to find restore files.
  ///
  /// It may ask the user to choose a location, but it never persists that
  /// choice and never replaces or releases the configured grant. It is exposed
  /// as read-only; close it with [StorageReadSession.close].
  @useResult
  Future<Result<StorageReadSession, BackupStorageFailure>>
  authorizeForDiscovery();
}

/// The bounded view of a destination. Other entries may exist when truncated.
typedef StorageListing = ({List<StoredObject> objects, bool truncated});

/// Reads one destination. A discovery view is temporary; a [StorageSession]
/// also writes through the same base capability.
abstract interface class StorageReadSession {
  StorageAccount get account;

  /// Exhausts all pages. Prefix matching is literal, not a backend query.
  @useResult
  Future<Result<List<StoredObject>, BackupStorageFailure>> list({
    required String mimeType,
    String? namePrefix,
  });

  /// Inspects at most [maxObjects] entries before filtering. This operation
  /// never reads file contents to verify a durability receipt.
  @useResult
  Future<Result<StorageListing, BackupStorageFailure>> listBounded({
    required String mimeType,
    required int maxObjects,
    String? namePrefix,
  });

  @useResult
  Future<Result<Uint8List, BackupStorageFailure>> read(
    StoredObject object, {
    required int maxBytes,
  });

  /// Releases this view. It never revokes the configured grant: a discovery
  /// view drops only the temporary authorization it obtained, and a full
  /// session releases local resources with [StorageSession.dispose].
  Future<void> close();
}

abstract interface class StorageSession implements StorageReadSession {
  @useResult
  Future<Result<StoredObject, BackupStorageFailure>> create({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  });

  @useResult
  Future<Result<void, BackupStorageFailure>> delete(StoredObject object);

  /// Revokes the grant; disposal alone never revokes it.
  @useResult
  Future<Result<void, BackupStorageFailure>> disconnect();

  void dispose();
}

/// A live account binding, suitable for admitting a local effect without
/// starting another provider request or choosing an account.
abstract interface class AccountBoundStorageSession implements StorageSession {
  bool get isAccountCurrent;
}

final class StorageAccount {
  final String id;
  final String? displayName;

  /// Identifies the unconfirmed choice a session opened by an interactive
  /// authorization stands for; null when the grant was already configured.
  final String? pendingPick;

  const StorageAccount({required this.id, this.displayName, this.pendingPick});
}

final class StoredObject {
  final String id;
  final String name;
  final int? size;
  final DateTime? createdAt;
  final DateTime? modifiedAt;
  final String? md5;
  final Durability durability;

  const StoredObject({
    required this.id,
    required this.name,
    this.size,
    this.createdAt,
    this.modifiedAt,
    this.md5,
    required this.durability,
  });
}

/// Backend-relative acknowledgement, refreshed by listing before pruning.
enum Durability { pending, durable }
