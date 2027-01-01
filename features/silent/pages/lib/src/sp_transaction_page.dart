import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, FormatAmount;

enum SpTransactionDirectionDisplay { receive, send, selfSend }

enum SpTransactionStatusDisplay {
  unconfirmed,
  confirmedUnverified,
  verified,
  verifyFailed,
}

class SpTransactionPage extends StatelessWidget {
  final SpTransactionDirectionDisplay direction;
  final SpTransactionStatusDisplay status;
  final int amountSat;
  final bool hideAmounts;
  final String? fiat;
  final DateTime? timestamp;
  final String txId;
  final int? blockHeight;
  final int? feeSat;
  final VoidCallback? onExplorer;
  final VoidCallback? onShare;
  final VoidCallback onClose;
  final VoidCallback? onOpenValidation;

  /// Uses a back chevron instead of a close icon for the same exit action.
  final bool showBackButton;

  const SpTransactionPage({
    super.key,
    required this.direction,
    required this.status,
    required this.amountSat,
    required this.hideAmounts,
    required this.txId,
    required this.onClose,
    this.fiat,
    this.timestamp,
    this.blockHeight,
    this.feeSat,
    this.onExplorer,
    this.onShare,
    this.onOpenValidation,
    this.showBackButton = false,
  });

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    final incoming = direction == SpTransactionDirectionDisplay.receive;
    final confirmed = status == SpTransactionStatusDisplay.verified;
    final isVerificationFailed =
        status == SpTransactionStatusDisplay.verifyFailed;
    final clickable =
        status == SpTransactionStatusDisplay.confirmedUnverified ||
        isVerificationFailed;
    final validation = clickable ? onOpenValidation : null;
    final tone = isVerificationFailed
        ? BullStatusTone.error
        : validation != null
        ? BullStatusTone.warning
        : BullStatusTone.neutral;
    final title = direction == SpTransactionDirectionDisplay.selfSend
        ? loc.silentSelfSend
        : confirmed
        ? incoming
              ? loc.silentReceived
              : loc.silentSent
        : incoming
        ? loc.silentIncomingPayment
        : loc.silentTransactionTitle;
    final statusText = switch (status) {
      SpTransactionStatusDisplay.unconfirmed => loc.silentUnconfirmed,
      SpTransactionStatusDisplay.confirmedUnverified => loc.silentVerifying,
      SpTransactionStatusDisplay.verified => loc.silentConfirmed,
      SpTransactionStatusDisplay.verifyFailed => loc.silentVerificationFailed,
    };
    final statusValue = validation == null
        ? Text(
            statusText,
            style: context.bullType.body.copyWith(
              color: tone.textColor(context),
            ),
          )
        : BullTextLink(
            text: statusText,
            onTap: validation,
            textAlign: TextAlign.end,
          );
    final amountText = hideAmounts
        ? loc.amountHidden
        : bullSatsMagnitude(
            amountSat,
            BitcoinUnit.sats,
            bullDateLocale(context),
          );
    final hideSign =
        hideAmounts || direction == SpTransactionDirectionDisplay.selfSend;
    final fee = feeSat;
    return BullPageShell(
      title: title,
      onBack: showBackButton ? onClose : null,
      onAction: showBackButton ? null : onClose,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullAmountHero(
            amount: amountText,
            unit: BitcoinUnit.sats.code.toUpperCase(),
            fiat: hideAmounts ? null : fiat,
            sign: hideSign
                ? BullAmountSign.none
                : incoming
                ? BullAmountSign.credit
                : BullAmountSign.debit,
          ),
          const Gap(BullSpacing.lg),
          BullDetailsTable(
            framed: false,
            items: [
              if (timestamp case final date?)
                BullDetailsTableItem(
                  label: loc.silentTransactionDateLabel,
                  displayValue: bullDateAndTime(context, date),
                  mutedLabel: true,
                ),
              BullDetailsTableItem(
                label: loc.silentTransactionIdLabel,
                displayWidget: _identifier(context, loc),
                mutedLabel: true,
                singleLineLabel: true,
              ),
              BullDetailsTableItem(
                label: loc.silentTransactionStatus,
                displayWidget: statusValue,
                mutedLabel: true,
                singleLineLabel: true,
              ),
              BullDetailsTableItem(
                label: loc.silentNetworkLabel,
                displayValue: loc.silentNetworkName,
                mutedLabel: true,
                singleLineLabel: true,
              ),
              if (blockHeight case final height?)
                BullDetailsTableItem(
                  label: loc.silentBlockRowLabel,
                  displayValue: '$height',
                  mutedLabel: true,
                  singleLineLabel: true,
                ),
              if (fee != null && fee > 0)
                BullDetailsTableItem(
                  label: loc.silentFeeLabel,
                  mutedLabel: true,
                  displayWidget: _fee(context, loc, fee),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _identifier(BuildContext context, SilentLocalizations loc) =>
      BullValueLink(
        value: txId,
        semanticsLabel: loc.silentTransactionIdLabel,
        textAlign: TextAlign.end,
        copiedMessage: loc.copiedToClipboard,
        copyLabel: loc.copyDialogButton,
        actions: [
          if (onExplorer case final action?)
            BullValueAction(label: loc.viewerViewInExplorer, onPressed: action),
          if (onShare case final action?)
            BullValueAction(label: loc.silentShare, onPressed: action),
        ],
      );

  Widget _fee(BuildContext context, SilentLocalizations loc, int fee) {
    final label = loc.silentFeeLabel;
    final value = hideAmounts
        ? loc.amountHidden
        : bullSignedAmount(FormatAmount.sats(fee), BullAmountSign.debit);
    final valueWidget = hideAmounts
        ? null
        : BullAmountText(
            amount: bullSignedAmount(
              FormatAmount.satsMagnitude(fee),
              BullAmountSign.debit,
            ),
            unit: BitcoinUnit.sats.code,
            semanticsLabel: value,
            textAlign: TextAlign.end,
          );
    return BullTextLink(
      text: value,
      textWidget: valueWidget,
      textAlign: TextAlign.end,
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: label,
          rows: const [],
          total: BullFeeLine(
            label: label,
            value: value,
            valueWidget: valueWidget,
          ),
          explanation: '',
        ),
      ),
    );
  }
}
