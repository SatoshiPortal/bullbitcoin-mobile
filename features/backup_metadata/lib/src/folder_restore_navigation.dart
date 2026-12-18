part of 'backup_metadata_feature.dart';

typedef _FolderCopyPage = Widget Function(
  List<DiscoveredBackup> copies,
  VoidCallback onClose,
  ValueChanged<bool> onApplied,
);

enum FolderCopyPreviewOutcome { cancelled, applied, partial, unavailable }

/// Opens the usual copy list and preview, but never visits a location picker
/// or discovers backups for other wallets.
Future<FolderCopyPreviewOutcome> chooseAnotherFolderCopy(
  BuildContext context,
  FolderRestoreSource source,
) async {
  if (!source.hasCopies ||
      source._copies.any((copy) => !copy.scope.isCurrent)) {
    return FolderCopyPreviewOutcome.unavailable;
  }
  return await Navigator.of(context).push<FolderCopyPreviewOutcome>(
        MaterialPageRoute(
          builder: (context) => source._page(
            source._copies,
            () => Navigator.of(context).pop(FolderCopyPreviewOutcome.cancelled),
            (complete) => Navigator.of(context).pop(
              complete
                  ? FolderCopyPreviewOutcome.applied
                  : FolderCopyPreviewOutcome.partial,
            ),
          ),
        ),
      ) ??
      FolderCopyPreviewOutcome.cancelled;
}
