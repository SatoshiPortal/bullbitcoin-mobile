import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:silent/silent.dart' show Silent, SilentSendLinkAvailability;
import 'package:sync/sync.dart' show parseBitcoinAddress;

import '../incoming_payment_link.dart';
import '../send_failure.dart';

typedef SelectedSilentLink = ({Bip21PaymentRequest request, bool useSp});

/// Validates both instructions before considering fallback. The capability
/// reads only local admission facts; a session is not needed to choose a rail.
final class SelectSilentPaymentLinkUsecase {
  final Silent _silent;

  const SelectSilentPaymentLinkUsecase(this._silent);

  Future<Result<SelectedSilentLink?, SendFailure>> execute(
    SilentPaymentLink link,
    BitcoinNetwork network, {
    required bool Function() isCurrent,
  }) async {
    final valid = await _silent.validateSendLink(link.address, network);
    if (!isCurrent() || valid is Err) return const Ok(null);

    String? fallback;
    if (link.bitcoinAddress case final address?) {
      switch (parseBitcoinAddress(address, network)) {
        case Ok(:final value):
          fallback = value;
        case Err():
          return const Ok(null);
      }
    }

    final availability = await _silent.canReceiveSendLink(network);
    if (!isCurrent()) return const Ok(null);
    final bool useSp;
    switch (availability) {
      case Ok(value: SilentSendLinkAvailability.available):
        useSp = true;
      case Ok(value: SilentSendLinkAvailability.absent):
        useSp = false;
      case Ok(value: SilentSendLinkAvailability.revoked):
        return const Ok(null);
      case Err():
        return const Err(SendUnexpectedFailure('SP link availability unknown'));
    }
    final address = useSp ? link.address : fallback;
    if (address == null) return const Ok(null);
    return Ok((
      useSp: useSp,
      request: Bip21PaymentRequest(
        network: network,
        uri: '',
        address: address,
        amountSat: link.amountSat,
        label: useSp ? '' : PaymentRequest.sanitizePaymentLabel(link.label),
      ),
    ));
  }
}
