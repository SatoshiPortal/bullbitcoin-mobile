import '../generated/l10n/exchange_localizations.dart'
    show ExchangeLocalizations;

import 'package:bull_ui/bull_ui.dart';

/// The copy of [ExchangeAcceleratePage], already translated.
typedef ExchangeAccelerateCopy = ({
  String headline,
  String feeRate,
  String networkFees,
  String confirmationTime,
  String explanation,
  String confirm,
  String wait,
});

/// Paying the network fee to send a batched payout now (prototype
/// `ex-accelerate`): what it costs and how soon it confirms, then Confirm
/// express withdrawal or Wait for free withdrawal.
class ExchangeAcceleratePage extends StatelessWidget {
  const ExchangeAcceleratePage({
    super.key,
    required this.copy,
    required this.feeRate,
    required this.networkFee,
    required this.networkFeeUnit,
    required this.confirmationTime,
    required this.onBack,
    required this.onConfirm,
    this.networkFeeFiat,
    this.problem,
    this.busy = false,
  });

  final ExchangeAccelerateCopy copy;

  /// Rate magnitude in sat/vB.
  final String feeRate;

  final String networkFee;
  final String networkFeeUnit;

  /// The fee in fiat, under it, such as `≈ $1.03`.
  final String? networkFeeFiat;

  /// Such as `~10 minutes`.
  final String confirmationTime;

  /// Back and Wait for free withdrawal: the route can be opened with nothing
  /// under it, so leaving is the flow's event, never implied.
  final VoidCallback onBack;
  final VoidCallback onConfirm;
  final String? problem;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final loc = ExchangeLocalizations.of(context);
    final fiat = networkFeeFiat;
    final valueStyle = type.body.copyWith(
      fontWeight: FontWeight.w500,
      color: colors.onSurface,
    );
    Widget value(String amount, String unit) => BullAmountText(
      amount: amount,
      unit: unit,
      style: valueStyle,
      textAlign: TextAlign.end,
    );
    return BullPageShell(
      title: loc.buyAccelerateTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: busy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              copy.headline,
              style: type.pageTitle.copyWith(color: colors.text),
            ),
          ),
          const Gap(BullSpacing.sm),
          Text(
            loc.buyAccelerateMessage,
            style: type.body.copyWith(color: colors.text),
          ),
          const Gap(BullSpacing.md),
          BullDetailsTable(
            framed: false,
            items: [
              BullDetailsTableItem(
                label: copy.feeRate,
                displayWidget: value(feeRate, 'sat/vB'),
              ),
              BullDetailsTableItem(
                label: copy.networkFees,
                displayWidget: fiat == null
                    ? value(networkFee, networkFeeUnit)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          value(networkFee, networkFeeUnit),
                          Text(
                            fiat,
                            textAlign: TextAlign.end,
                            style: type.caption.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
              ),
              BullDetailsTableItem(
                label: copy.confirmationTime,
                displayValue: confirmationTime,
              ),
            ],
          ),
          const Gap(BullSpacing.xs),
          Text(
            copy.explanation,
            style: type.caption.copyWith(color: colors.textMuted),
          ),
          if (problem case final message?) ...[
            const Gap(BullSpacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: type.body.copyWith(color: colors.error),
              ),
            ),
          ],
        ],
      ),
      footer: BullActionStack(
        primary: BullStackAction(
          label: copy.confirm,
          onPressed: busy ? null : onConfirm,
        ),
        secondary: [
          BullStackAction(label: copy.wait, onPressed: busy ? null : onBack),
        ],
      ),
    );
  }
}
