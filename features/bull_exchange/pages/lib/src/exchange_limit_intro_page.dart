import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_no_balance.dart';

/// The shared keyboard-aware layout of the limit-order steps.
final class ExchangeLimitStepPage extends StatelessWidget {
  final String? title;
  final VoidCallback? onBack;
  final Widget body;
  final List<Widget> bottom;
  final bool busy;

  const ExchangeLimitStepPage({
    this.title,
    required this.onBack,
    required this.body,
    this.bottom = const [],
    this.busy = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullScaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            BullTopBar(title: title ?? loc.limitOrdersTitle, onBack: onBack),
            BullFadingLinearProgress(trigger: busy),
            Expanded(
              child: BullKeyboardActions(
                doneText: loc.doneButton,
                disableScroll: true,
                nextFocus: false,
                child: body,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: bottom.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, widget) in bottom.indexed) ...[
                      if (index > 0) const Gap(12),
                      widget,
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// First screen of a limit order, or its funding detour.
final class ExchangeLimitIntroPage extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onAction;
  final bool hasBalance;

  const ExchangeLimitIntroPage({
    required this.onBack,
    required this.onAction,
    this.hasBalance = true,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return ExchangeLimitStepPage(
      onBack: onBack,
      bottom: [
        if (hasBalance)
          BullButton.primary(
            label: loc.continueButton,
            uppercase: true,
            onPressed: onAction,
          ),
      ],
      body: hasBalance
          ? BullScrollableColumn(
              padding: const EdgeInsets.symmetric(
                horizontal: BullSpacing.page,
                vertical: BullSpacing.md,
              ),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    loc.limitOrdersIntroTitle,
                    style: context.bullType.pageTitle,
                  ),
                ),
                const Gap(BullSpacing.sm),
                Text(
                  loc.limitOrdersIntroDescription,
                  style: context.bullType.body.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
                const Gap(BullSpacing.xl),
                BullSteps(
                  steps: [
                    BullStep(loc.limitOrdersIntroBulletPrice),
                    BullStep(loc.limitOrdersIntroBulletBalance),
                    BullStep(loc.limitOrdersIntroBulletExecution),
                  ],
                ),
              ],
            )
          : Padding(
              padding: const EdgeInsets.all(BullSpacing.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(),
                  ExchangeNoBalance(
                    title: loc.limitOrdersInsufficientBalance,
                    message: loc.limitOrdersInsufficientBalanceMessage,
                    fundLabel: loc.limitOrdersFundAccount,
                    onFund: onAction,
                  ),
                ],
              ),
            ),
    );
  }
}
