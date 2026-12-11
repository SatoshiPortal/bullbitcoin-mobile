import 'package:bull_ui/bull_ui.dart';

/// The alternative swap form used when an Ark wallet is available.
class ArkSwapPage extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final String description;
  final String transferModeLabel;
  final ValueChanged<bool>? onExternal;
  final String fromLabel;
  final Widget? from;
  final Widget direction;
  final String toLabel;
  final Widget to;
  final String amountLabel;
  final Widget amount;
  final String balance;
  final String maxLabel;
  final String? error;
  final String? feeReview;
  final String continueLabel;
  final VoidCallback? onContinue;

  const ArkSwapPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.description,
    required this.transferModeLabel,
    this.onExternal,
    required this.fromLabel,
    this.from,
    required this.direction,
    required this.toLabel,
    required this.to,
    required this.amountLabel,
    required this.amount,
    required this.balance,
    required this.maxLabel,
    this.error,
    this.feeReview,
    required this.continueLabel,
    this.onContinue,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.lg),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  const Gap(BullSpacing.xs),
                  BullInfoCard(
                    description: description,
                    bgColor: context.bull.surface,
                    tagColor: context.bull.text,
                  ),
                  const Gap(BullSpacing.md),
                  Row(
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      ExcludeSemantics(
                        child: BullText(transferModeLabel, role: .body),
                      ),
                      BullSwitch(
                        value: false,
                        semanticLabel: transferModeLabel,
                        onChanged: onExternal,
                      ),
                    ],
                  ),
                  const Gap(BullSpacing.md),
                  BullText(fromLabel, role: .body),
                  const Gap(BullSpacing.xxs),
                  ?from,
                  Align(alignment: Alignment.centerRight, child: direction),
                  BullText(toLabel, role: .body),
                  const Gap(BullSpacing.xxs),
                  to,
                  const Gap(BullSpacing.lg),
                  BullText(amountLabel, role: .body),
                  const Gap(BullSpacing.xs),
                  amount,
                  const Gap(BullSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: BullText(
                          balance,
                          role: .label,
                          color: context.bull.textMuted,
                        ),
                      ),
                      BullButton.secondary(
                        size: .small,
                        label: maxLabel,
                        onPressed: null,
                      ),
                    ],
                  ),
                  const Gap(BullSpacing.xs),
                  if (error case final error?)
                    BullText(error, role: .label, color: context.bull.error),
                  if (feeReview case final fee?) ...[
                    const Gap(BullSpacing.md),
                    BullText(fee, role: .label, color: context.bull.textMuted),
                  ],
                  const Gap(BullSpacing.lg),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(BullSpacing.lg),
            child: BullButton.primary(
              label: continueLabel,
              onPressed: onContinue,
            ),
          ),
        ],
      ),
    ),
  );
}
