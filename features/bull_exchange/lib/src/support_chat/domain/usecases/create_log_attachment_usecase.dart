import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:exchange/exchange.dart';

import '../exchange_support_chat_failure.dart';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:intl/intl.dart';
import 'package:meta/meta.dart';

class CreateLogAttachmentUsecase {
  @useResult
  Future<Result<SupportChatMessageAttachment, ExchangeSupportChatFailure>>
  execute() async {
    try {
      List<String> logs;
      try {
        logs = await log.readLogs();
      } catch (e) {
        logs = [
          'timestamp\tlevel\tmessage\terror\ttrace',
          '${DateTime.now().toIso8601String()}\tINFO\tNo logs file found or logs could not be read: ${e.runtimeType}\t\t',
        ];
      }

      if (logs.isEmpty) {
        logs = [
          'timestamp\tlevel\tmessage\terror\ttrace',
          '${DateTime.now().toIso8601String()}\tINFO\tNo logs have been recorded yet\t\t',
        ];
      }

      final logContent = logs.join('\n');
      final bytes = Uint8List.fromList(utf8.encode(logContent));

      final random = Random.secure();
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());

      const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
      final randomAlphanumeric = String.fromCharCodes(
        Iterable.generate(
          8,
          (_) => chars.codeUnitAt(random.nextInt(chars.length)),
        ),
      );

      final fileName = '$timestamp.BullLog.$randomAlphanumeric.txt';

      return Ok(
        SupportChatMessageAttachment(
          attachmentId: 'temp_logs_${DateTime.now().millisecondsSinceEpoch}',
          fileName: fileName,
          fileType: 'text/plain',
          fileSize: bytes.length,
          fileData: bytes,
          createdAt: DateTime.now(),
        ),
      );
    } catch (e, st) {
      log.warning(
        'Failed to build log attachment',
        error: e.runtimeType,
        trace: st,
      );
      return Err(AttachLogsFailure('${e.runtimeType}'));
    }
  }
}
