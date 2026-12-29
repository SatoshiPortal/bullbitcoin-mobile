import '../generated/l10n/receive_localizations.dart' show ReceiveLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

typedef ReceiveAmountLimits = ({int min, int max});

enum ReceiveAmountLimitWarning { belowMinimum, aboveMaximum }

enum ReceiveAmountAction { createInvoice, creatingInvoice, continueFlow }

/// The receive amount step, shared by the Lightning entry and amount routes
/// (prototype `r-ln-amount`): a prompt, the amount as the screen's hero, the
/// limits under it, the less used options, and the action at the foot.
class ReceiveAmountPage extends StatelessWidget {
  const ReceiveAmountPage({
    super.key,
    required this.amountInput,
    this.advancedSettings,
    required this.action,
    required this.onContinue,
    this.limits,
    this.limitWarning,
    this.arrivesAsLiquid = false,
    this.failure,
  });

  final Widget amountInput;
  final Widget? advancedSettings;
  final ReceiveAmountAction action;
  final VoidCallback? onContinue;
  final ReceiveAmountLimits? limits;
  final ReceiveAmountLimitWarning? limitWarning;
  final bool arrivesAsLiquid;
  final String? failure;

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final muted = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    final warningText = switch ((limitWarning, limits)) {
      (ReceiveAmountLimitWarning.belowMinimum, final bounds?) =>
        loc.receiveBelowMinimum(
          FormatAmount.decimal(bounds.min, locale: loc.localeName),
        ),
      (ReceiveAmountLimitWarning.aboveMaximum, final bounds?) =>
        loc.receiveAboveMaximum(
          FormatAmount.decimal(bounds.max, locale: loc.localeName),
        ),
      _ => null,
    };
    final limitsText = switch (limits) {
      final bounds? when warningText != null => loc.receiveLimits(
        FormatAmount.decimal(bounds.min, locale: loc.localeName),
        FormatAmount.decimal(bounds.max, locale: loc.localeName),
      ),
      _ => null,
    };
    final continueLabel = switch (action) {
      ReceiveAmountAction.creatingInvoice => loc.receiveCreatingInvoice,
      ReceiveAmountAction.createInvoice => loc.receiveCreateInvoice,
      ReceiveAmountAction.continueFlow => loc.receiveContinue,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                // At least the viewport tall, the free space split between the
                // prompt, the amount and the options. The amount editor
                // measures itself with a LayoutBuilder, so no intrinsic sizing.
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: BullSpacing.page),
                      child: Semantics(
                        header: true,
                        child: Text(
                          loc.receiveAmountPrompt.toUpperCase(),
                          style: context.bullType.sectionLabel.copyWith(
                            color: context.bull.textMuted,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: BullSpacing.md,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          amountInput,
                          const Gap(BullSpacing.xs),
                          if (warningText case final label?)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                label,
                                textAlign: TextAlign.center,
                                style: muted.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: context.bull.primaryText,
                                ),
                              ),
                            ),
                          if (limitsText case final label?)
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              style: muted,
                            ),
                          if (arrivesAsLiquid) ...[
                            const Gap(BullSpacing.xxs),
                            Text(
                              loc.receiveArrivesAsLiquid,
                              textAlign: TextAlign.center,
                              style: muted,
                            ),
                          ],
                          if (failure case final label?)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: BullSpacing.sm,
                              ),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  style: context.bullType.body.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: context.bull.error,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Without options the amount still sits in the middle.
                    advancedSettings ?? const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.xs,
              BullSpacing.page,
              BullSpacing.md,
            ),
            child: BullButton.primary(
              label: continueLabel,
              onPressed: onContinue,
              uppercase: true,
            ),
          ),
        ),
      ],
    );
  }
}
