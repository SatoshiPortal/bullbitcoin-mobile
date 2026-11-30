import 'package:satoshifier/bbqr.dart';

/// Where a multi-part (BBQR) scan stands after one more part.
sealed class MultipartProgress {
  const MultipartProgress();
}

final class MultipartPartial extends MultipartProgress {
  final int received;
  final int total;

  const MultipartPartial({required this.received, required this.total});
}

/// All parts were read; [payload] is the joined transaction or PSBT.
final class MultipartComplete extends MultipartProgress {
  final String payload;

  const MultipartComplete(this.payload);
}

/// The parts joined into something other than a transaction or PSBT.
final class MultipartUnreadable extends MultipartProgress {
  const MultipartUnreadable();
}

/// Collects the parts of one BBQR code across scans.
class MultipartReader {
  Bbqr _bbqr = Bbqr();

  static bool isPart(String payload) => BbqrOptions.isValid(payload);

  Future<MultipartProgress> add(String payload) async {
    try {
      final (transaction, bbqr) = await _bbqr.scanTransaction(payload);
      if (transaction != null) {
        reset();
        return MultipartComplete(transaction.data);
      }
      _bbqr = bbqr;
      final total = bbqr.options?.total ?? 0;
      return MultipartPartial(received: bbqr.parts.length, total: total);
    } on FailedToParseBbqr {
      reset();
      return const MultipartUnreadable();
    }
  }

  void reset() => _bbqr = Bbqr();
}
