import 'package:backup_metadata/backup_metadata.dart';
import 'package:backup_metadata/src/presentation/backup_wallet_draft.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

BackupGroup _group(
  String id, {
  bool watchOnly = false,
  bool ambiguous = false,
}) => BackupGroup(
  id: id,
  displayName: id,
  network: BitcoinNetwork.regtest,
  bitcoinWalletIds: ['w$id'],
  liquidWalletIds: const [],
  bitcoinPublicDescriptors: ['d$id'],
  seedBackupVerified: true,
  secretReference: watchOnly ? null : 'secret$id',
  ambiguous: ambiguous,
);

BackupRunStatus _status(List<BackupGroupStatus> groups) => BackupRunStatus(
  destination: null,
  groups: groups,
  unsupported: const [],
  unattributedCount: 0,
);

void main() {
  final fresh = _status([
    BackupGroupStatus(group: _group('a'), included: false),
    BackupGroupStatus(group: _group('b'), included: false),
    BackupGroupStatus(group: _group('cold', watchOnly: true), included: false),
    BackupGroupStatus(
      group: _group('shared', ambiguous: true),
      included: false,
    ),
  ]);

  test('a first choice selects the wallets with a recovery phrase only', () {
    final draft = BackupWalletDraft.from(fresh);
    expect(draft.selected, {'a', 'b'});
    expect(draft.committed, isEmpty);
  });

  test('a later choice starts from what is committed', () {
    final draft = BackupWalletDraft.from(
      _status([
        BackupGroupStatus(group: _group('a'), included: false),
        BackupGroupStatus(
          group: _group('cold', watchOnly: true),
          included: true,
        ),
        BackupGroupStatus(
          group: _group('shared', ambiguous: true),
          included: true,
        ),
      ]),
    );
    expect(draft.committed, {'cold'});
    expect(draft.selected, {'cold'});
  });

  test('edits change the draft, not what is committed, and can be dropped', () {
    final committed = BackupWalletDraft.from(
      _status([
        BackupGroupStatus(group: _group('a'), included: true),
        BackupGroupStatus(group: _group('b'), included: false),
      ]),
    );
    final edited = committed.set('b', on: true).set('a', on: false);
    expect(edited.selected, {'b'});
    expect(edited.committed, {'a'});
    expect(committed.selected, {'a'}, reason: 'the draft is immutable');
    expect(edited.discard().selected, {'a'});
  });

  test('discarding restores the defaults of a first choice', () {
    final edited = BackupWalletDraft.from(fresh)
        .set('a', on: false)
        .set('b', on: false);
    expect(edited.isEmpty, isTrue);
    expect(edited.discard().selected, {'a', 'b'});
  });
}
