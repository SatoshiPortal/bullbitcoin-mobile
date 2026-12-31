import 'dart:convert';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:send/src/broadcast_signed_tx/domain/push_tx.dart';

// Example URL from Coldcard/firmware docs/nfc-pushtx.md.
const _example =
    'https://mempool.space/pushtx#t=AgAAAAOHqK3w3hC6PSC0buthnJA5R9Y88WAlEvm9cifNVUPhIwAAAABqRzBEAiB-M9YprNYoohqHdQHg4wY_qcEMwDmyIQH8prykk8-0KwIgARxcojKrtixicouiUxhk4jQq_MAl11ptIgHDlRjgk5ABIQM4bgMAVDbDSr_9CvLjbg5nxrWnDGI-kVmkfL81GXZtCf____8OaH0RxW7DjZKdIF6rvbHvvyFGCBQ0PTgpx20nA_wbLgAAAABqRzBEAiBwUFigORJDPK8ptnYPAntjV-RUn1jAuzphicQstwVv-QIgEbMC8FWXQ5Jve5DaAqKJsqoj3peK83iub_oOkmbiYg4BIQO5Ehn2t0oUG3hnK4cBnwCwMc33DcdJ8aSMWzRQ_wjZL_____-UG6M-eBeAun-EZp6EbVypvVJ3mXCQrN_fUDn-kwoEnQAAAABqRzBEAiAgFAtVTpQYTKplc9NuV7Ws7ZFYeNO8BCS4ozgWrgd2ogIgGTTcw98xQdcGWeWQhVfVm_vZorBIOYovQPQeK0Lg9t8BIQLPWPioVWvj1z4NMHBCkeirYOUalCa83wbSH0CREnGZvv____8CjM_wCAAAAAAZdqkUIJA8_yqzaj0NzhvYVEIBno5gETGIrIzP8AgAAAAAGXapFEaV7xTyleuEX9OejdlUlsz7RTr0iKwAAAAA&c=hre47vyMC78&n=XTN';

void main() {
  final example = Uri.parse(_example);
  final payload = Uri.splitQueryString(example.fragment)['t'];
  if (payload == null) throw StateError('Fixture lacks a transaction');
  final bytes = base64Url.decode(base64Url.normalize(payload));

  test('decodes the checksum-verified Coldcard example', () {
    final parsed = PushTx.tryParse(example);
    expect(parsed?.uri, example);
    expect(parsed?.transactionHex, hex.encode(bytes));
  });

  test('accepts parameters appended to a query prefix', () {
    for (final prefix in ['?', '?mode=offline&']) {
      final uri = Uri.parse(
        'https://mempool.space/pushtx$prefix${example.fragment}',
      );
      expect(PushTx.tryParse(uri)?.transactionHex, hex.encode(bytes));
    }
  });

  test('does not combine or choose between query and fragment payloads', () {
    for (final parameters in [
      '?t=$payload#c=hre47vyMC78',
      '?%74=AA#${example.fragment}',
      '?${example.fragment}#c=hre47vyMC78',
    ]) {
      expect(
        PushTx.tryParse(Uri.parse('https://mempool.space/pushtx$parameters')),
        isNull,
      );
    }
  });

  test('rejects missing, truncated, altered and old-format checksums', () {
    final old = base64Url.encode(sha256.convert(bytes).bytes.take(4).toList());
    for (final uri in [
      _example.replaceFirst('&c=hre47vyMC78', ''),
      _example.replaceFirst('hre47vyMC78', 'hre47vyM'),
      _example.replaceFirst('hre47vyMC78', 'ire47vyMC78'),
      _example.replaceFirst('hre47vyMC78', old),
    ]) {
      expect(PushTx.tryParse(Uri.parse(uri)), isNull);
    }
  });
}
