import 'package:bull_ark/src/domain/ark_invoice_amount.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

/// A regtest invoice for 17,000 sats.
const invoiceOf17000 =
    'lnbcrt170u1p4nya34sp5cj8gameuvrn36wvn3pzvmq76x9g3c3n2ts4dlxz27r7lqjd54k4qpp5cz270fsh47h4am447espm3px3xquuvnkt6mkku6tcgkwkld6mqmsdqqxqy9gcqcqzgz9qyysgqhn2dx5pj9qc3f69sxyfye9ekwxye9fgf7220rrancc5avygtee04tezc9ntzef5emdvfs74s0ecp63xdm0p5d2uqfmngrshzkhektjgqerh2pq';

void main() {
  test('reads the amount an invoice asks for', () {
    for (final text in [
      invoiceOf17000,
      ' lightning:$invoiceOf17000 ',
      invoiceOf17000.toUpperCase(),
    ]) {
      expect(arkInvoiceAmount(text), Sats.fromInt(17000));
    }
  });

  test('anything else asks for no amount', () {
    for (final text in ['', 'lnbcrt1', 'tark1abc', 'bcrt1qabc', 'ln']) {
      expect(arkInvoiceAmount(text), isNull);
    }
  });
}
