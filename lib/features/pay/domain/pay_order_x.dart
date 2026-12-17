import 'package:bb_mobile/core/exchange/domain/entity/order.dart';

/// The exchange decides the type of the order a payment creates: a Sell when
/// the recipient is the user's own account, a Fiat Payment otherwise.
extension PayOrderX on Order {
  bool get isPayOrder => this is FiatPaymentOrder || this is SellOrder;

  String? get bitcoinAddress => switch (this) {
    SellOrder(:final bitcoinAddress) ||
    FiatPaymentOrder(:final bitcoinAddress) => bitcoinAddress,
    _ => null,
  };

  String? get liquidAddress => switch (this) {
    SellOrder(:final liquidAddress) ||
    FiatPaymentOrder(:final liquidAddress) => liquidAddress,
    _ => null,
  };

  String? get lightningInvoice => switch (this) {
    SellOrder(:final lightningInvoice) ||
    FiatPaymentOrder(:final lightningInvoice) => lightningInvoice,
    _ => null,
  };

  double? get exchangeRateAmount => switch (this) {
    SellOrder(:final exchangeRateAmount) ||
    FiatPaymentOrder(:final exchangeRateAmount) => exchangeRateAmount,
    _ => null,
  };

  String? get exchangeRateCurrency => switch (this) {
    SellOrder(:final exchangeRateCurrency) ||
    FiatPaymentOrder(:final exchangeRateCurrency) => exchangeRateCurrency,
    _ => null,
  };

  String? get paymentDescription => switch (this) {
    SellOrder(:final paymentDescription) ||
    FiatPaymentOrder(:final paymentDescription) => paymentDescription,
    _ => null,
  };

  String get payoutAmountToDisplay =>
      '${payoutAmount.toStringAsFixed(2)} $payoutCurrency';

  String? get recipientToDisplay {
    final candidates = switch (this) {
      SellOrder(
        :final beneficiaryName,
        :final beneficiaryLabel,
        :final beneficiaryAccountNumber,
        :final beneficiaryETransferAddress,
        :final lightningAddress,
      ) ||
      FiatPaymentOrder(
        :final beneficiaryName,
        :final beneficiaryLabel,
        :final beneficiaryAccountNumber,
        :final beneficiaryETransferAddress,
        :final lightningAddress,
      ) => [
        beneficiaryName,
        beneficiaryLabel,
        beneficiaryAccountNumber,
        beneficiaryETransferAddress,
        lightningAddress,
      ],
      _ => const <String?>[],
    };
    for (final candidate in candidates) {
      if (candidate != null && candidate.isNotEmpty) return candidate;
    }
    return null;
  }
}
