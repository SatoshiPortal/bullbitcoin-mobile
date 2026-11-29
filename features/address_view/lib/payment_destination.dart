import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:satoshifier/payment_request.dart' show PaymentRequest;

import 'src/domain/detect_bitcoin_string_usecase.dart';
import 'src/domain/payment_destination.dart';
import 'src/domain/validate_payment_destination_usecase.dart';

export 'src/domain/detect_bitcoin_string_usecase.dart'
    show DetectBitcoinStringUsecase;
export 'src/domain/payment_destination.dart';
export 'src/ui/widgets/full_screen_scanner_page.dart';
export 'src/ui/widgets/payment_destination_field.dart'
    show PaymentDestinationField;

/// Shared destination validation; never resolves an invoice or sends funds.
final class PaymentDestinations {
  const PaymentDestinations();

  /// Parses and checks a payment request on whichever network it names, so a
  /// caller can report a foreign one. Regtest destinations, which share
  /// prefixes with other networks, are only read while [active] is regtest.
  /// Throws a [FormatException] for anything that is not one.
  Future<PaymentRequest> detectOnAnyNetwork(
    String data, {
    required NetworkEnv active,
  }) => DetectBitcoinStringUsecase().execute(
    data: data,
    environment: active == NetworkEnv.regtest ? active : null,
  );

  Future<PaymentDestination?> validate(
    String raw, {
    required Set<PaymentDestinationType> acceptedTypes,
    bool allowLnurl = true,
  }) => const ValidatePaymentDestinationUsecase().execute(
    raw,
    acceptedTypes: acceptedTypes,
    allowLnurl: allowLnurl,
  );
}
