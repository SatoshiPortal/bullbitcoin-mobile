import 'package:primitives/primitives.dart';
import 'package:satoshifier/lightning_address.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
