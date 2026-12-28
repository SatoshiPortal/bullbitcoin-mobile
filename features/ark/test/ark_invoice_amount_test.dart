import 'package:bolt11_decoder/bolt11_decoder.dart';
import 'package:bull_ark/src/domain/ark_invoice_amount.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

/// A regtest invoice for 17,000 sats.
const invoiceOf17000 =
    'lnbcrt170u1p4nya34sp5cj8gameuvrn36wvn3pzvmq76x9g3c3n2ts4dlxz27r7lqjd54k4qpp5cz270fsh47h4am447espm3px3xquuvnkt6mkku6tcgkwkld6mqmsdqqxqy9gcqcqzgz9qyysgqhn2dx5pj9qc3f69sxyfye9ekwxye9fgf7220rrancc5avygtee04tezc9ntzef5emdvfs74s0ecp63xdm0p5d2uqfmngrshzkhektjgqerh2pq';

/// A regtest invoice that can be paid for 60 seconds.
const expiringInvoice =
    'lnbcrt20u1p4n92j0dqvv4u8q6tjv4jqpp54xjhzpz4f9y0cvwe8tewdd99d3nzfmq82y69dcf4p6d8cr9ynkjssp5pyysjzgfpyysjzgfpyysjzgfpyysjzgfpyysjzgfpyysjzgfpyys9qyysgqxqzpucqzysqpzhtk54xnucqn2p3c7syyymx69hjwnvt5dvlewy48l7e7rp2ml42k5g7j6tf6vn7efx5uzsp9eds6lm4fgncr5jfufvc4ky98eakusqy7sgrx';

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

  test('an invoice expires once its own lifetime has passed', () {
    DateTime at(int seconds) =>
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    final made = Bolt11PaymentRequest(expiringInvoice).timestamp.toInt();
    for (final text in [expiringInvoice, 'lightning:$expiringInvoice']) {
      expect(arkInvoiceExpired(text, at(made + 59)), isFalse);
      expect(arkInvoiceExpired(text, at(made + 60)), isTrue);
    }
  });

  test('text that is no invoice never counts as expired', () {
    for (final text in ['', 'lnbcrt1', 'tark1abc', 'bcrt1qabc']) {
      expect(arkInvoiceExpired(text, DateTime.utc(2100)), isFalse);
    }
  });
}
