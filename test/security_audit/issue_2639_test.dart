// Security audit reproducer for https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2639
// Finding: the Coldcard PushTx checksum is parsed but never verified.
// Regression test for the fix.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Security audit #2639 PushTx checksum', () {
    test('checksum is verified before payload parsing', () {
      const feature = 'features/send/lib/src/broadcast_signed_tx';
      final parser = File('$feature/domain/push_tx.dart').readAsStringSync();
      final verify = parser.indexOf('sha256.convert(bytes)');
      final reject = parser.indexOf(
        'if (checksumBytes[i] != digest[offset + i]) return null;',
      );
      final encode = parser.indexOf('hex.encode(bytes)');
      expect(parser, contains("uri.scheme != 'https'"));
      expect(verify, isNonNegative);
      expect(reject, greaterThan(verify));
      expect(encode, greaterThan(reject));
      expect(parser, contains('return PushTx._(uri, hex.encode(bytes));'));

      final usecase = File('$feature/domain/read_push_tx_nfc_uri_usecase.dart')
          .readAsStringSync();
      expect(usecase, contains('PushTx.tryParse(value)'));
      expect(usecase, contains('final PushTx pushTx => Ok(pushTx)'));
      expect(usecase, contains('null => const Err(InvalidPushTxFailure())'));

      final cubit = File('$feature/presentation/broadcast_signed_tx_cubit.dart')
          .readAsStringSync();
      expect(
        cubit,
        matches(
          r'case Ok\(value: final pushTx\):\s*await _parseTransaction\(\s*'
          r'pushTx\.transactionHex,',
        ),
      );
    });
  });
}
