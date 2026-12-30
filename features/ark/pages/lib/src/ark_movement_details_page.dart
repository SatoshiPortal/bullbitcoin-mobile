import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../generated/l10n/ark_localizations.dart';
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
  final bool unfundedBoard;
  final bool outcomeUnknown;
  final ArkMovementDetailsNotice? notice;
  final List<ArkMovementDetailRowData> rows;

  const ArkMovementDetailsData({
    required this.title,
    required this.incoming,
    required this.sats,
    required this.hidden,
    required this.unfundedBoard,
    required this.outcomeUnknown,
    this.notice,
    required this.rows,
  });
}

class ArkMovementDetailsPage extends StatelessWidget {
  final ArkMovementDetailsData data;
  final VoidCallback onClose;

  const ArkMovementDetailsPage({
    super.key,
    required this.data,
    required this.onClose,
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
    return BullPageShell(
      title: title,
      onBack: onClose,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.sats case final sats?) ...[
            BullAmountHero(
              amount: data.hidden
                  ? loc.arkHiddenAmount
                  : bullSatsMagnitude(
                      sats.toInt(),
                      BitcoinUnit.sats,
                      bullDateLocale(context),
                    ),
              unit: BitcoinUnit.sats.code.toUpperCase(),
              sign: data.hidden || data.unfundedBoard
                  ? BullAmountSign.none
                  : switch (data.incoming) {
                      true => BullAmountSign.credit,
                      false => BullAmountSign.debit,
                      null => BullAmountSign.none,
                    },
            ),
            const Gap(BullSpacing.lg),
          ],
          BullDetailsTable(
            framed: false,
            items: [for (final row in data.rows) _item(context, loc, row)],
          ),
          if (data.outcomeUnknown) ...[
            const Gap(BullSpacing.md),
            BullNotice(body: loc.arkOperationUnknown, tinted: true),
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
      ),
    );
  }

  BullDetailsTableItem _item(
    BuildContext context,
    ArkLocalizations loc,
    ArkMovementDetailRowData row,
  ) {
    BullDetailsTableItem link(
      String label,
      String text,
      VoidCallback onTap, {
      String? copyValue,
    }) => BullDetailsTableItem(
      label: label,
      displayValue: text,
      mutedLabel: true,
      singleLineLabel: true,
      displayWidget: BullTextLink(
        text: text,
        onTap: onTap,
        copyValue: copyValue,
        copiedMessage: loc.arkCopied,
        textAlign: TextAlign.end,
      ),
    );
    BullDetailsTableItem plain(String label, String text) =>
        BullDetailsTableItem(
          label: label,
          displayValue: text,
          mutedLabel: true,
          singleLineLabel: true,
        );
    return switch (row) {
      ArkMovementDateRow(:final at) => plain(
        loc.arkDetailsDate,
        bullDateAndTime(context, at.toLocal()),
      ),
      ArkMovementTransactionRow(:final transactionId, :final onTap) => link(
        loc.arkTransactionId,
        bullShortIdentifier(transactionId),
        onTap,
        copyValue: transactionId,
      ),
      ArkMovementWalletRow(:final incoming) => plain(
        incoming ? loc.arkMovementToWallet : loc.arkMovementFromWallet,
        loc.arkTitle,
      ),
      ArkMovementAddressRow(:final address, :final onTap) => link(
        loc.arkMovementAddress,
        bullShortIdentifier(address),
        onTap,
        copyValue: address,
      ),
      ArkMovementStatusRow(:final status) => plain(
        loc.arkMovementStatus,
        switch (status) {
          ArkMovementDisplayStatus.pending => loc.arkOperationPending,
          ArkMovementDisplayStatus.successful => loc.arkOperationCompleted,
          ArkMovementDisplayStatus.failed => loc.arkOperationFailed,
          ArkMovementDisplayStatus.unknown => loc.arkUnknownState,
        },
      ),
      ArkMovementFeeRow(:final sats, :final debit, :final onTap) => link(
        loc.arkTxDetailsFees,
        data.hidden
            ? loc.arkHiddenAmount
            : debit
            ? bullSignedAmount(arkSatsText(context, sats), BullAmountSign.debit)
            : arkSatsText(context, sats),
        onTap,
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
  final VoidCallback onTap;

  const ArkMovementTransactionRow({
    required this.transactionId,
    required this.onTap,
  });
}

final class ArkMovementWalletRow extends ArkMovementDetailRowData {
  final bool incoming;

  const ArkMovementWalletRow({required this.incoming});
}

final class ArkMovementAddressRow extends ArkMovementDetailRowData {
  final String address;
  final VoidCallback onTap;

  const ArkMovementAddressRow({required this.address, required this.onTap});
}

final class ArkMovementStatusRow extends ArkMovementDetailRowData {
  final ArkMovementDisplayStatus status;

  const ArkMovementStatusRow(this.status);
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
