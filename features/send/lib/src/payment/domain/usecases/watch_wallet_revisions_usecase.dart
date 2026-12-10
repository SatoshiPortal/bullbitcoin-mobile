import 'package:sync/sync.dart';

/// Invalidates this feature's read model without triggering network work.
final class WatchWalletRevisionsUsecase {
  final Stream<WalletRevision> _revisions;
  const WatchWalletRevisionsUsecase(this._revisions);

  Stream<String> execute({String? walletId}) => _revisions
      .where((revision) => walletId == null || revision.key.id == walletId)
      .map((revision) => revision.key.id);
}
