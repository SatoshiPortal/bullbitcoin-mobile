import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:sync/src/domain/wallet_revision.dart' show WriterUnchanged;
import 'package:sync/src/revision/revision_store_datasource.dart';
import 'package:sync/src/writer/native_store_paths.dart';
import 'package:sync/src/revision/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/writer/native_write_session.dart';
import 'package:sync/src/writer/writer_session.dart';
import 'package:sync/protocol.dart';
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';

import 'native_funding.dart' show fundBitcoinNativeStore;

WalletRevision fundStoredBitcoin(
  String root,
  BitcoinWalletDescriptor descriptor,
) {
  final revisions = RevisionStoreDatasource.openExisting(
    revisionStorePath(root),
  );
  try {
    revisions.begin(descriptor.key, WriteIntent.sync);
    fundBitcoinNativeStore(root, descriptor);
    return revisions.finish(descriptor.key).stamp;
  } finally {
    revisions.close();
  }
}

({bool needsSync, int? issued}) storedStartupReadiness(
  String root,
  WalletKey key,
) {
  final revisions = RevisionStoreDatasource.openExisting(
    revisionStorePath(root),
  );
  try {
    final record =
        revisions.record(key) ?? (throw StateError('Missing revision'));
    return (needsSync: record.needsSync, issued: record.issued);
  } finally {
    revisions.close();
  }
}

/// A real local writer, suspended while holding its own lease, before any
/// durable intent. It releases through the foreground's normal writer path.
final class HeldStartupWriter {
  final entered = Completer<void>();
  final release = Completer<void>();

  Future<Result<WalletRevision, SyncFailure>> hold(
    ForegroundStores stores,
    WalletCatalogPort catalogue,
    WalletRevision stamp,
  ) async =>
      (await WriterSession.app(
            documentsDirectory: stores.documentsDirectory,
            revisions: stores.writer.revisions,
            reader: stores.revisions as SqliteWalletRevisionReader,
            sessions: SdkWriteSessions(stores.documentsDirectory),
            catalog: catalogue,
          ).run(stamp.key, WriteIntent.receive, () async {
            entered.complete();
            await release.future;
            return WriterUnchanged(stamp);
          }, expectedLifecycle: stamp.lifecycle))
          .map((outcome) => outcome.revision);
}
