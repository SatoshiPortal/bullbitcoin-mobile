import 'package:bull_logger/bull_logger.dart';
import 'package:exchange/exchange.dart';
import 'package:file_system/file_system.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../attachment_filename_sanitizer.dart';
import '../exchange_support_chat_failure.dart';

/// Lets the user pick one document from the device and turns it into a chat
/// attachment. An empty list means the picker was dismissed.
class PickFileAttachmentUsecase {
  /// Largest file the chat attaches, the exchange's document upload limit.
  static const maxFileSizeBytes = 10 * 1024 * 1024;

  final FileSystem _fileSystem;
  final DateTime Function() _now;

  PickFileAttachmentUsecase({
    required this._fileSystem,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  @useResult
  Future<Result<List<SupportChatMessageAttachment>, ExchangeSupportChatFailure>>
  execute() async {
    final PickedDocument? document;
    switch (await _fileSystem.pick()) {
      case Err(:final failure):
        log.warning(
          'Support chat file picker failed',
          error: failure.logMessage,
        );
        return Err(PickFilesFailure(failure.logMessage));
      case Ok(:final value):
        document = value;
    }
    if (document == null) return const Ok([]);

    // The picker may copy the selection into the app cache. The attachment
    // carries its bytes in memory, so that copy is removed on every path.
    try {
      switch (await _fileSystem.read(document, maxBytes: maxFileSizeBytes)) {
        case Err(failure: FileSystemTooLargeFailure()):
          return const Err(AttachmentTooLargeFailure());
        case Err(:final failure):
          log.warning(
            'Support chat file could not be read',
            error: failure.logMessage,
          );
          return Err(PickFilesFailure(failure.logMessage));
        case Ok(:final value) when value.isEmpty:
          return const Err(PickFilesFailure('empty file'));
        case Ok(:final value):
          final now = _now();
          final id = 'temp_file_${now.millisecondsSinceEpoch}';
          return Ok([
            SupportChatMessageAttachment(
              attachmentId: id,
              fileName: sanitizeAttachmentFileName(
                document.name,
                attachmentId: id,
              ),
              fileType: _mimeType(document.extension),
              fileSize: value.length,
              fileData: value,
              createdAt: now,
            ),
          ]);
      }
    } finally {
      if (await _fileSystem.clearTemporaryFiles() case Err(:final failure)) {
        log.warning(
          'Failed to clear picked file copies',
          error: failure.logMessage,
        );
      }
    }
  }

  static String _mimeType(String? extension) =>
      switch (extension?.toLowerCase()) {
        'pdf' => 'application/pdf',
        'png' => 'image/png',
        'gif' => 'image/gif',
        'jpg' || 'jpeg' => 'image/jpeg',
        'heic' => 'image/heic',
        'txt' || 'log' => 'text/plain',
        'csv' => 'text/csv',
        _ => 'application/octet-stream',
      };
}
