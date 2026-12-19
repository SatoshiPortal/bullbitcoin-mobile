import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/fund_flow.dart';
import 'package:bull_exchange/src/funding/widgets/fund_exchange_scam_warning_card.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullCheckbox,
        BullFadingLinearProgress,
        BullSpacing,
        BullText,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show ExchangeAmountProblem;
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';

/// The scam-warning consent, shown exactly while the consent gate asks,
/// sends, re-reads or failed (FUND-7, FUND-8). It cannot be dismissed while
/// the consent is being sent or re-read.
class FundConsentSheet extends StatefulWidget {
  const FundConsentSheet({
    super.key,
    required this.gate,
    required this.onEvent,
  });

  final ConsentGateState gate;
  final void Function(FundFlowEvent event) onEvent;

  @override
  State<FundConsentSheet> createState() => _FundConsentSheetState();
}

class _FundConsentSheetState extends State<FundConsentSheet> {
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    final gate = widget.gate;
    final busy = switch (gate) {
      ConsentSubmitting() || ConsentVerifying() => true,
      ConsentRequired() ||
      ConsentAsking() ||
      ConsentFailed() ||
      ConsentUnverified() ||
      ConsentGateGiven() ||
      ConsentDeclined() ||
      ConsentSessionEnded() => false,
    };
    final problem = switch (gate) {
      ConsentFailed() => context.loc.fundExchangeScamConsentError,
      ConsentUnverified() => context.loc.fundExchangeScamConsentUnverified,
      ConsentRequired() ||
      ConsentAsking() ||
      ConsentSubmitting() ||
      ConsentVerifying() ||
      ConsentGateGiven() ||
      ConsentDeclined() ||
      ConsentSessionEnded() => null,
    };
    final retry = gate is ConsentFailed || gate is ConsentUnverified;
    return PopScope(
      canPop: !busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BullFadingLinearProgress(
            height: 3,
            trigger: busy,
            backgroundColor: context.appColors.surface,
            foregroundColor: context.appColors.primary,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 0.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Prototype `ex-scam`: a plain sheet, the tactics and the
                  // confirmation.
                  Semantics(
                    header: true,
                    child: BullText(
                      context.loc.fundExchangeWarningTitle,
                      style: context.bullType.sheetTitle,
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                  BullText(
                    context.loc.fundExchangeWarningDescription,
                    style: context.bullType.body,
                    color: context.bull.textSecondary,
                  ),
                  const Gap(BullSpacing.sm),
                  const FundExchangeScamWarningCard(),
                ],
              ),
            ),
          ),
          Padding(
            // The sheet may be full height: keep the button out of the
            // system gesture zone.
            padding: EdgeInsets.fromLTRB(
              16.0,
              16.0,
              16.0,
              MediaQuery.paddingOf(context).bottom + 16.0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!retry)
                  MergeSemantics(
                    child: InkWell(
                      onTap: busy
                          ? null
                          : () => setState(() => _confirmed = !_confirmed),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: BullSpacing.xs,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BullCheckbox(
                              checked: _confirmed,
                              onChanged: busy
                                  ? null
                                  : (value) =>
                                        setState(() => _confirmed = value),
                            ),
                            const Gap(BullSpacing.sm),
                            Expanded(
                              child: BullText(
                                context.loc.fundExchangeWarningConfirmation,
                                style: context.bullType.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const Gap(16.0),
                if (problem != null) ...[
                  ExchangeAmountProblem(problem),
                  const Gap(8.0),
                ],
                if (retry)
                  BullButton.primary(
                    uppercase: true,
                    label: context.loc.retry,
                    onPressed: () => widget.onEvent(const FundRetryPressed()),
                  )
                else
                  BullButton.primary(
                    uppercase: true,
                    label: context.loc.fundExchangeContinueButton,
                    onPressed: (!_confirmed || busy)
                        ? null
                        : () => widget.onEvent(const FundConsentAccepted()),
                  ),
                const Gap(8.0),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
