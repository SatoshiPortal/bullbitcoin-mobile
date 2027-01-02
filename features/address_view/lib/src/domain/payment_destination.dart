enum PaymentDestinationType {
  bitcoin,
  liquid,
  lightningAddress,
  lightningInvoice,
}

/// A parsed destination accepted by the receiving flow's capabilities.
final class PaymentDestination {
  final String raw;
  final String address;
  final PaymentDestinationType type;
  final int? amountSat;

  /// Whether it belongs to a test network; a Lightning address names none.
  final bool isTestnet;
  final bool isLnurl;

  /// The invoice asks for a fraction of a sat that [amountSat] rounds up.
  final bool hasFraction;

  /// When a Lightning invoice can no longer be paid.
  final DateTime? expiresAt;

  const PaymentDestination({
    required this.raw,
    required this.address,
    required this.type,
    this.amountSat,
    this.isTestnet = false,
    this.isLnurl = false,
    this.hasFraction = false,
    this.expiresAt,
  });
}
