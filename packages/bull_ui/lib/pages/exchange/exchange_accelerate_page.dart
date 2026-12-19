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
    required this.confirmationTime,
    required this.onBack,
    required this.onConfirm,
    this.networkFeeFiat,
    this.problem,
    this.busy = false,
  });

  final ExchangeAccelerateCopy copy;

  /// Such as `12 sat/vB`.
  final String feeRate;

  /// Such as `1,692 sats`.
  final String networkFee;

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
    final loc = BullUiLocalizations.of(context);
    final fiat = networkFeeFiat;
    return BullPageShell(
      title: loc.buyAccelerateTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(
        height: 3,
        trigger: busy,
        backgroundColor: colors.background,
        foregroundColor: colors.primary,
      ),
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
              BullDetailsTableItem(label: copy.feeRate, displayValue: feeRate),
              BullDetailsTableItem(
                label: copy.networkFees,
                displayValue: fiat == null ? networkFee : null,
                displayWidget: fiat == null
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            networkFee,
                            textAlign: TextAlign.end,
                            style: type.body.copyWith(
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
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

/// The mark of a finished exchange step for `BullSuccessScreen`'s icon: the
/// [icon] in a green disc, such as the bolt of an accelerated payout
/// (prototype `ex-accelerate-done`) or the repeat of a recurring buy
/// (`ex-dca-done`).
class ExchangeSuccessIcon extends StatelessWidget {
  const ExchangeSuccessIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: context.bull.success,
        shape: BoxShape.circle,
      ),
      child: BullIcon(icon, size: 36, color: context.bull.onPrimaryFixed),
    ),
  );
}
