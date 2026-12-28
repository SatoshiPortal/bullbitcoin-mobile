import 'package:primitives/primitives.dart';
import 'package:scanning/scanning.dart';

import 'broadcast_signed_tx_failure.dart';
import 'push_tx.dart';

final class ReadPushTxNfcUriUsecase {
  const ReadPushTxNfcUriUsecase();

  Future<Result<PushTx, BroadcastSignedTxFailure>> execute() async {
    return switch (await readNfcUri()) {
      Ok(:final value) => switch (PushTx.tryParse(value)) {
        final PushTx pushTx => Ok(pushTx),
        null => const Err(InvalidPushTxFailure()),
      },
      Err(failure: NfcFormatFailure()) => const Err(InvalidPushTxFailure()),
      Err(failure: NfcTransportFailure()) => const Err(PushTxReadFailure()),
    };
  }
}
