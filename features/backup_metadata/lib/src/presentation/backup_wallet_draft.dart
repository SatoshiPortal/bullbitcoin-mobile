import '../domain/entities/backup_status.dart';

/// The wallets the user is choosing for a backup, apart from what is saved.
///
/// Edits change only the draft. What is committed changes when the user
/// confirms, so leaving the page discards the edits: a new draft is made from
/// the status each time a choice starts.
final class BackupWalletDraft {
  /// Groups the journal backs up today.
  final Set<String> committed;
  final Set<String> _initial;
  final Set<String> selected;

  const BackupWalletDraft._(this.committed, this._initial, this.selected);

  /// The draft of a choice that starts now. With nothing committed, every
  /// group that can be backed up separately and has a recovery phrase is
  /// selected; a watch-only group is the user's to add.
  factory BackupWalletDraft.from(BackupRunStatus status) {
    final committed = {
      for (final entry in status.groups)
        if (entry.included && !entry.group.ambiguous) entry.group.id,
    };
    final initial = committed.isNotEmpty
        ? committed
        : {
            for (final entry in status.groups)
              if (!entry.group.ambiguous && !entry.group.isWatchOnly)
                entry.group.id,
          };
    return BackupWalletDraft._(committed, initial, initial);
  }

  bool get isEmpty => selected.isEmpty;

  bool contains(String id) => selected.contains(id);

  /// Returns the draft with [id] switched on or off.
  BackupWalletDraft set(String id, {required bool on}) => BackupWalletDraft._(
    committed,
    _initial,
    on ? {...selected, id} : ({...selected}..remove(id)),
  );

  /// Returns the draft as it was when the choice started.
  BackupWalletDraft discard() =>
      BackupWalletDraft._(committed, _initial, _initial);
}
