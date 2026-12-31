import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/lightning_address.dart';
import 'package:satoshifier/payment_request.dart';

import '../send_failure.dart';

typedef LightningAddressResolver =
    Future<Result<Bolt11PaymentRequest, LightningAddressFailure>> Function(
      String address,
      Sats amount,
      Network network,
    );

class ResolveLightningAddressUsecase {
  final LightningAddressResolver _resolve;

  const ResolveLightningAddressUsecase({
    this._resolve = resolveLightningAddress,
  });

  @useResult
  Future<Result<Bolt11PaymentRequest, SendFailure>> execute({
    required String lightningAddress,
    required int amountSat,
    required Network network,
  }) async {
    if (amountSat <= 0) {
      return const Err(SendInvoiceAmountRequiredFailure());
    }
    return (await _resolve(
      lightningAddress,
      Sats.fromInt(amountSat),
      network,
    )).mapErr(
      (failure) => switch (failure) {
        LightningAddressDescriptionHashMismatch() =>
          const SendLnurlDescriptionHashMismatchFailure(),
        LightningAddressProviderRejected() =>
          const SendLnurlProviderRejectedFailure(),
        InvalidLightningAddressInvoice() =>
          const SendLnurlInvalidInvoiceFailure(),
        LightningAddressUnavailable() => const SendLnurlUnavailableFailure(),
      },
    );
  }
}
