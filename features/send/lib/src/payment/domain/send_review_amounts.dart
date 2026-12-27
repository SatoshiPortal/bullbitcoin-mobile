import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/transactions.dart';

enum ReviewFeeKind { network, lockup, claim, server, service, original, sender }

/// Payment principal, sender debit and prepared output total are distinct.
final class SendReviewAmounts {
  final int? recipient;
  final int? debit;
  final int? fee;
  final int? preparedOutputTotal;
  final bool estimated;
  final List<({ReviewFeeKind kind, int sats})> components;

  /// The provider's rate behind the service component, in percent units.
  final double? providerFeePercent;

  const SendReviewAmounts({
    this.recipient,
    this.debit,
    this.fee,
    this.preparedOutputTotal,
    this.estimated = false,
    this.components = const [],
    this.providerFeePercent,
  });

  factory SendReviewAmounts.swap({
    required int? credit,
    required int? funding,
    required int? networkFee,
    SwapFees? fees,
    double? providerPercent,
  }) {
    final providerFees = funding != null && credit != null && funding >= credit
        ? funding - credit
        : null;
    final claim = fees?.claimFee ?? 0;
    final server = fees?.serverNetworkFees ?? 0;
    final itemized = providerFees != null && claim + server <= providerFees;
    final service = providerFees == null
        ? null
        : providerFees - (itemized ? claim + server : 0);
    return SendReviewAmounts(
      recipient: credit,
      debit: funding == null || networkFee == null
          ? null
          : funding + networkFee,
      fee: networkFee == null || providerFees == null
          ? null
          : networkFee + providerFees,
      components: [
        if (networkFee != null) (kind: ReviewFeeKind.lockup, sats: networkFee),
        if (itemized && claim > 0) (kind: ReviewFeeKind.claim, sats: claim),
        if (itemized && server > 0) (kind: ReviewFeeKind.server, sats: server),
        if (service != null && service > 0)
          (kind: ReviewFeeKind.service, sats: service),
      ],
      providerFeePercent: itemized && service != null && service > 0
          ? providerPercent
          : null,
    );
  }

  factory SendReviewAmounts.payment({
    required int reviewedAmount,
    required int recipientCount,
    required List<int> preparedRecipientAmounts,
    required bool amountUnavailable,
    required int? networkFee,
    int? preparedOutputTotal,
    bool willAttemptPayjoin = false,
    PayjoinSenderSession? session,
    WalletTransaction? observed,
  }) {
    final reviewed =
        recipientCount > 1 && preparedRecipientAmounts.length == recipientCount
        ? preparedRecipientAmounts.fold<int>(0, (sum, sats) => sum + sats)
        : reviewedAmount;
    final payment = session?.amount?.value.toInt() ?? reviewed;
    final recipient = payment > 0 && !amountUnavailable ? payment : null;
    if (session != null &&
        observed != null &&
        observed.txId == session.txId &&
        observed.walletId == session.walletId &&
        observed.network == session.network &&
        observed.isOutgoing) {
      // Derive the sender's fee from its wallet-relative debit, not the fee of the whole transaction.
      final senderFee = observed.amountSat + observed.feeSat - payment;
      if (senderFee >= 0) {
        return SendReviewAmounts(
          recipient: recipient,
          debit: payment + senderFee,
          fee: senderFee,
          components: [
            (
              kind: observed.txId == session.originalTxId
                  ? ReviewFeeKind.network
                  : ReviewFeeKind.sender,
              sats: senderFee,
            ),
          ],
        );
      }
    }
    if (session?.isCompleted == true &&
        session?.txId != session?.originalTxId) {
      return SendReviewAmounts(recipient: recipient);
    }
    final estimated = session?.isOngoing ?? willAttemptPayjoin;
    return SendReviewAmounts(
      recipient: recipient,
      debit: recipient == null || networkFee == null
          ? null
          : recipient + networkFee,
      fee: networkFee,
      preparedOutputTotal: estimated ? preparedOutputTotal : null,
      estimated: estimated,
      components: [
        if (networkFee != null)
          (
            kind: estimated ? ReviewFeeKind.original : ReviewFeeKind.network,
            sats: networkFee,
          ),
      ],
    );
  }
}
