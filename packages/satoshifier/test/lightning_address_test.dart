import 'package:primitives/primitives.dart';
import 'package:rust_bindings/boltz.dart' show BoltzError;
import 'package:satoshifier/lightning_address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (kind, cause, expected) in [
    (
      'Lnurl',
      'DescriptionHashMismatch',
      isA<LightningAddressDescriptionHashMismatch>(),
    ),
    ('Lnurl', 'ProviderRejected', isA<LightningAddressProviderRejected>()),
    ('Lnurl', 'AmountMismatch', isA<InvalidLightningAddressInvoice>()),
    ('Lnurl', 'WrongNetwork', isA<InvalidLightningAddressInvoice>()),
    ('Lnurl', 'InvoiceExpired', isA<InvalidLightningAddressInvoice>()),
    ('Lnurl', 'InvalidInvoice', isA<InvalidLightningAddressInvoice>()),
    ('Lnurl', 'InsecureUrl', isA<InvalidLightningAddressInvoice>()),
    ('Lnurl', 'LocalAddress', isA<InvalidLightningAddressInvoice>()),
    ('Lnurl', 'Unreachable', isA<LightningAddressUnavailable>()),
    ('Lnurl', 'UnknownCause', isA<LightningAddressUnavailable>()),
    ('Lnurl', null, isA<LightningAddressUnavailable>()),
    ('HTTP', 'ProviderRejected', isA<LightningAddressUnavailable>()),
  ]) {
    test('maps $kind/$cause without sharing the provider message', () {
      final failure = mapBoltzLnurlError(
        BoltzError(
          kind: kind,
          causeKind: cause,
          message:
              'Provider detail for alice@example.com: DescriptionHashMismatch',
          status: 400,
        ),
      );

      expect(failure, expected);
      expect(failure.logMessage, isNull);
    });
  }

  test('a signet wallet gets no Lightning address invoice', () async {
    final result = await resolveLightningAddress(
      'user@example.com',
      Sats.fromInt(1000),
      BitcoinNetwork.signet,
    );

    expect(
      result,
      isA<Err<Object, LightningAddressFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<InvalidLightningAddressInvoice>(),
      ),
    );
  });
}
