import 'package:flutter_test/flutter_test.dart';
import 'package:send/src/payment/domain/lightning_max_amount.dart';

void main() {
  int ceiling(int invoiceSat, {double percent = 0.1, int minerFees = 19}) =>
      submarineLockupCeilingSat(
        invoiceSat: invoiceSat,
        feePercent: percent,
        minerFeesSat: minerFees,
      );

  int most(int budgetSat, {double percent = 0.1, int minerFees = 19}) =>
      maxSubmarineInvoiceSat(
        budgetSat: budgetSat,
        feePercent: percent,
        minerFeesSat: minerFees,
      );

  test('the lockup ceiling rounds the percentage up and adds a satoshi', () {
    expect(ceiling(498000, percent: 0.25, minerFees: 0), 498000 + 1245 + 1);
    expect(ceiling(1001), 1001 + 2 + 19 + 1);
    expect(ceiling(1000), 1000 + 1 + 19 + 1);
  });

  test('the largest invoice fits its budget and the next one does not', () {
    for (final percent in [0.0, 0.1, 0.25, 0.5, 1.0]) {
      for (final minerFees in [0, 19, 300]) {
        for (var budget = 0; budget < 6000; budget++) {
          final invoice = most(budget, percent: percent, minerFees: minerFees);
          final reason = 'budget $budget, $percent%, miner fees $minerFees';
          if (invoice == 0) {
            expect(
              ceiling(1, percent: percent, minerFees: minerFees),
              greaterThan(budget),
              reason: reason,
            );
            continue;
          }
          expect(
            ceiling(invoice, percent: percent, minerFees: minerFees),
            lessThanOrEqualTo(budget),
            reason: reason,
          );
          expect(
            ceiling(invoice + 1, percent: percent, minerFees: minerFees),
            greaterThan(budget),
            reason: reason,
          );
        }
      }
    }
  });

  test('a wallet balance leaves at most two satoshis of the budget', () {
    for (final budget in [499278, 2100000, 21000000, 100000000]) {
      final invoice = most(budget, percent: 0.1);
      expect(budget - ceiling(invoice), inInclusiveRange(0, 1));
    }
  });

  test('no invoice fits a budget below the fees', () {
    expect(most(20), 0);
    expect(most(0), 0);
    expect(most(-5), 0);
  });

  test('refuses fees that cannot be real', () {
    expect(most(100000, percent: -1), 0);
    expect(most(100000, minerFees: -1), 0);
  });
}
