/// The most a submarine swap may ask the wallet to lock for an invoice of
/// [invoiceSat]: the invoice, the provider's percentage rounded up, its miner
/// fees and the one satoshi of rounding the swap engine tolerates in a quote.
int submarineLockupCeilingSat({
  required int invoiceSat,
  required double feePercent,
  required int minerFeesSat,
}) => invoiceSat + (feePercent * invoiceSat / 100).ceil() + minerFeesSat + 1;

/// The largest invoice whose lockup, at its ceiling, fits in [budgetSat]: what
/// the wallet can lock once the network fee of the lockup is set aside. Zero
/// when no invoice fits.
int maxSubmarineInvoiceSat({
  required int budgetSat,
  required double feePercent,
  required int minerFeesSat,
}) {
  int lockup(int invoiceSat) => submarineLockupCeilingSat(
    invoiceSat: invoiceSat,
    feePercent: feePercent,
    minerFeesSat: minerFeesSat,
  );

  if (feePercent < 0 || minerFeesSat < 0 || lockup(1) > budgetSat) return 0;
  // The division lands within a satoshi or two of the answer; the loops
  // settle the rounding of the percentage exactly.
  var invoiceSat = ((budgetSat - minerFeesSat - 1) / (1 + feePercent / 100))
      .floor();
  if (invoiceSat < 1) invoiceSat = 1;
  while (lockup(invoiceSat) > budgetSat) {
    invoiceSat--;
  }
  while (lockup(invoiceSat + 1) <= budgetSat) {
    invoiceSat++;
  }
  return invoiceSat;
}
