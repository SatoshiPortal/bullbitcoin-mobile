import 'package:primitives/primitives.dart' show BitcoinNetwork;
// Run with: fvm flutter test test/core_test/utils/payment_request_test.dart
// Requires native FFI (bdk) — use `flutter test`, not `dart test`.
// The HTTPS/LNAddress test (needs boltz FFI + network) lives in
// integration_test/payment_request_test.dart.

import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:satoshifier/_test_value.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const btcAddress = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

  const lnurlStr =
      'lnurl1dp68gurn8ghj7um9wfmxjcm99e3k7mf0v9cxj0m385ekvcenxc6r2c35xvukxefcv5'
      'mkvv34x5ekzd3ev56nyd3hxqurzepexejxxepnxscrvwfnv9nxzcn9xq6xyefhvgcxxcmyxy'
      'mnserxfq5fns';

  final bolt11Invoice = TestValue.bolt11Lowercase;

  setUpAll(BullSdk.init);

  group('PaymentRequest.parse', () {
    // bitcoin: URI whose lightning param is a LNURL with extra query params
    // (label, message). The parser must return bip21 with the bare lnurl string
    // in lightning — not the whole "lnurl1…&label=…" fragment.
    test('BIP21 with LNURL lightning param, label, and message', () async {
      final input =
          'bitcoin:$btcAddress?lightning=$lnurlStr&label=Donation&message=Thanks';
      final result = await PaymentRequest.parse(input);
      expect(result, isA<Bip21PaymentRequest>());
      final bip21 = result as Bip21PaymentRequest;
      expect(bip21.address.toLowerCase(), btcAddress);
      expect(bip21.lightning, lnurlStr);
      expect(bip21.label, 'Donation');
      expect(bip21.message, 'Thanks');
      expect(bip21.network, BitcoinNetwork.mainnet);
    });

    // bitcoin: URI whose lightning param is a standard Bolt11 invoice.
    test('BIP21 with Bolt11 lightning param', () async {
      final input = 'bitcoin:$btcAddress?lightning=$bolt11Invoice';
      final result = await PaymentRequest.parse(input);
      expect(result, isA<Bip21PaymentRequest>());
      final bip21 = result as Bip21PaymentRequest;
      expect(bip21.address.toLowerCase(), btcAddress);
      expect(bip21.lightning, bolt11Invoice);
      expect(bip21.network, BitcoinNetwork.mainnet);
    });
  });
}
