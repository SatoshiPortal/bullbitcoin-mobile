import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:transactions_pages/transactions_pages.dart';

import 'ark_activity_page.dart';
import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

enum ArkMovementDetailsTitle {
  paymentSent,
  payment,
  board,
  renewal,
  exit,
  lightningReceive,
  expiryPayout,
  unknown,
}

/// What became of an expired VTXO, said under the details of its payout.
enum ArkMovementDetailsNotice { payoutPending, payoutPaid, payoutNone }

final class ArkMovementDetailsData {
  final ArkMovementDetailsTitle title;
  final bool? incoming;
  final BigInt? sats;
  final bool hidden;

  /// What [sats] is worth, under the amount; null when no price is known.
  final String? fiat;
  final bool unfundedBoard;
  final ArkMovementDisplayStatus status;
  final ArkMovementDetailsNotice? notice;

  /// Of a pending Board: what it has, out of what it needs.
  final ({int current, int required})? confirmations;
  final List<ArkMovementDetailRowData> rows;

  const ArkMovementDetailsData({
    required this.title,
    required this.incoming,
    required this.sats,
    required this.hidden,
    this.fiat,
    required this.unfundedBoard,
    required this.status,
    this.notice,
    this.confirmations,
    required this.rows,
  });
}

class ArkMovementDetailsPage extends StatelessWidget {
  final ArkMovementDetailsData data;
  final VoidCallback onClose;
  final Future<void> Function() onRefresh;

  /// Returns to the payment's status view, for a payment that has one.
  final VoidCallback? onViewStatus;

  const ArkMovementDetailsPage({
    super.key,
    required this.data,
    required this.onClose,
    required this.onRefresh,
    this.onViewStatus,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final title = switch (data.title) {
      ArkMovementDetailsTitle.paymentSent => loc.arkDetailsPaymentSent,
      ArkMovementDetailsTitle.payment => loc.arkDetailsPayment,
      ArkMovementDetailsTitle.board => loc.arkBoardToArk,
      ArkMovementDetailsTitle.renewal => loc.arkMovementRenewal,
      ArkMovementDetailsTitle.exit => loc.arkMovementExit,
      ArkMovementDetailsTitle.lightningReceive =>
        loc.arkMovementLightningReceipt,
      ArkMovementDetailsTitle.expiryPayout => loc.arkMovementExpiryPayout,
      ArkMovementDetailsTitle.unknown => loc.arkUnknownState,
    };
    final (status, tone) = switch (data.status) {
      ArkMovementDisplayStatus.pending => (
        data.confirmations == null
            ? loc.arkOperationPending
            : loc.boardWaitingForConfirmations,
        BullStatusTone.warning,
      ),
      ArkMovementDisplayStatus.successful => (
        loc.arkOperationCompleted,
        BullStatusTone.success,
      ),
      ArkMovementDisplayStatus.canceled => (
        loc.exitStatusCanceled,
        BullStatusTone.neutral,
      ),
      ArkMovementDisplayStatus.failed => (
        loc.arkOperationFailed,
        BullStatusTone.error,
      ),
      ArkMovementDisplayStatus.unknown => (
        loc.arkUnknownState,
        BullStatusTone.neutral,
      ),
    };
    return TransactionDetailsViewPage(
      title: TransactionDetailsTitle.text(title),
      onClose: onClose,
      fromHistory: true,
      onRefresh: onRefresh,
      hero: switch (data.sats) {
        final sats? => transactionDetailsBitcoinHero(
          context,
          sats: sats.toInt(),
          unit: BitcoinUnit.sats,
          sign:
              data.unfundedBoard ||
                  data.status == ArkMovementDisplayStatus.canceled
              ? BullAmountSign.none
              : switch (data.incoming) {
                  true => BullAmountSign.credit,
                  false => BullAmountSign.debit,
                  null => BullAmountSign.none,
                },
          muted: false,
          fiat: data.fiat,
          status: status,
          statusTone: tone,
          onToggleUnit: null,
        ),
        null => null,
      },
      rows: [
        if (data.sats == null)
          TransactionDetailsTextRow(
            label: const TransactionDetailsLabel.kind(.status),
            value: status,
            tone: tone,
          ),
        if (data.confirmations case (:final current, :final required)?)
          TransactionDetailsTextRow(
            label: TransactionDetailsLabel.text(loc.confirmations),
            value: loc.boardConfirmationCount(current, required),
          ),
        for (final row in data.rows) _row(context, row),
      ],
      actions: [
        if (onViewStatus case final view?)
          (kind: TransactionDetailsActionKind.viewStatus, onPressed: view),
      ],
      extras: [
        if (data.status == ArkMovementDisplayStatus.unknown) ...[
          const Gap(BullSpacing.md),
          BullNotice(body: loc.arkOperationUnknown, tinted: true),
        ],
        if (data.status == ArkMovementDisplayStatus.canceled) ...[
          const Gap(BullSpacing.md),
          BullNotice(body: loc.exitDetailCanceled, tinted: true),
        ],
        if (data.notice case final notice?) ...[
          const Gap(BullSpacing.md),
          BullNotice(
            body: switch (notice) {
              ArkMovementDetailsNotice.payoutPending =>
                loc.arkExpiryPayoutPending,
              ArkMovementDetailsNotice.payoutPaid => loc.arkExpiryPayoutPaid,
              ArkMovementDetailsNotice.payoutNone => loc.arkExpiryPayoutNone,
            },
            tinted: true,
          ),
        ],
      ],
    );
  }

  TransactionDetailsRowItem _row(
    BuildContext context,
    ArkMovementDetailRowData row,
  ) {
    final loc = arkLocalizationsOf(context);
    return switch (row) {
      ArkMovementDateRow(:final at) => TransactionDetailsDateRow(time: at),
      ArkMovementTransactionRow(:final transactionId, :final onShare) =>
        TransactionDetailsIdentifierRow(
          label: const TransactionDetailsLabel.kind(.transactionId),
          value: transactionId,
          transactionId: true,
          onShare: onShare,
        ),
      ArkMovementWalletRow(:final incoming) => TransactionDetailsTextRow(
        label: TransactionDetailsLabel.kind(incoming ? .toWallet : .fromWallet),
        value: loc.arkTitle,
      ),
      ArkMovementDestinationWalletRow() => TransactionDetailsTextRow(
        label: const TransactionDetailsLabel.kind(.toWallet),
        value: loc.arkDefaultBitcoinWalletLabel,
      ),
      ArkMovementExpiryRow(:final height) => TransactionDetailsTextRow(
        label: TransactionDetailsLabel.text(loc.arkVtxosExpired),
        value: loc.arkVtxosBlockHeight('$height'),
      ),
      ArkMovementSourceRow(:final sats) => switch (sats) {
        final sats? => TransactionDetailsAmountRow(
          label: TransactionDetailsLabel.fromNamedWallet(
            loc.arkDefaultBitcoinWalletLabel,
          ),
          amount: TransactionDetailsAmount.sats(
            sats.toInt(),
            sign: BullAmountSign.debit,
          ),
        ),
        null => TransactionDetailsTextRow(
          label: const TransactionDetailsLabel.kind(.fromWallet),
          value: loc.arkDefaultBitcoinWalletLabel,
        ),
      },
      ArkMovementAddressRow(:final address, :final invoice, :final onTap) =>
        TransactionDetailsLinkRow(
          label: TransactionDetailsLabel.kind(
            invoice ? .lightningInvoice : .address,
          ),
          value: bullShortIdentifier(address),
          onTap: onTap,
        ),
      ArkMovementFeeRow(:final sats, :final debit, :final onTap) =>
        TransactionDetailsLinkRow(
          label: const TransactionDetailsLabel.kind(.fees),
          value: data.hidden
              ? TransactionsLocalizations.of(context).amountHidden
              : debit
              ? bullSignedAmount(
                  arkSatsText(context, sats),
                  BullAmountSign.debit,
                )
              : arkSatsText(context, sats),
          onTap: onTap,
        ),
      ArkMovementIdentifierRow(:final kind, :final value) =>
        TransactionDetailsIdentifierRow(
          label: switch (kind) {
            ArkMovementIdentifier.paymentHash => TransactionDetailsLabel.text(
              loc.arkPaymentHash,
            ),
            ArkMovementIdentifier.preimage =>
              const TransactionDetailsLabel.kind(.preimage),
            ArkMovementIdentifier.vtxo => TransactionDetailsLabel.text(
              loc.arkVtxo,
            ),
          },
          value: value,
          transactionId: false,
        ),
    };
  }
}

sealed class ArkMovementDetailRowData {
  const ArkMovementDetailRowData();
}

final class ArkMovementDateRow extends ArkMovementDetailRowData {
  final DateTime at;

  const ArkMovementDateRow(this.at);
}

final class ArkMovementTransactionRow extends ArkMovementDetailRowData {
  final String transactionId;
  final VoidCallback onShare;

  const ArkMovementTransactionRow({
    required this.transactionId,
    required this.onShare,
  });
}

final class ArkMovementWalletRow extends ArkMovementDetailRowData {
  final bool incoming;

  const ArkMovementWalletRow({required this.incoming});
}

/// The Secure Bitcoin wallet an expiry payout goes to.
final class ArkMovementDestinationWalletRow extends ArkMovementDetailRowData {
  const ArkMovementDestinationWalletRow();
}

/// The block the VTXO of an expiry payout expired at.
final class ArkMovementExpiryRow extends ArkMovementDetailRowData {
  final int height;

  const ArkMovementExpiryRow(this.height);
}

/// The Secure Bitcoin wallet a Board came from, with the amount that left it when known.
final class ArkMovementSourceRow extends ArkMovementDetailRowData {
  final BigInt? sats;

  const ArkMovementSourceRow({this.sats});
}

final class ArkMovementAddressRow extends ArkMovementDetailRowData {
  final String address;

  /// [address] is a Lightning invoice.
  final bool invoice;
  final VoidCallback onTap;

  const ArkMovementAddressRow({
    required this.address,
    this.invoice = false,
    required this.onTap,
  });
}

final class ArkMovementFeeRow extends ArkMovementDetailRowData {
  final BigInt sats;
  final bool debit;
  final VoidCallback onTap;

  const ArkMovementFeeRow({
    required this.sats,
    required this.debit,
    required this.onTap,
  });
}

enum ArkMovementIdentifier { paymentHash, preimage, vtxo }

/// A long identifier: shown short, opened whole and copied from there.
final class ArkMovementIdentifierRow extends ArkMovementDetailRowData {
  final ArkMovementIdentifier kind;
  final String value;

  const ArkMovementIdentifierRow({required this.kind, required this.value});
}
