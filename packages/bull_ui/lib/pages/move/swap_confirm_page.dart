import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, BackButton, PreferredSize, Scaffold, Size;

class SwapConfirmPage extends StatelessWidget {
  final String title;
  final String transferLabel;
  final String amount;
  final String? conversion;
  final bool confirming;
  final VoidCallback? onBack;
  final Widget details;
  final ({String title, String message})? error;
  final String actionLabel;
  final VoidCallback? onAction;
  final ({String label, VoidCallback onPressed})? secondary;

  const SwapConfirmPage({
    super.key,
    required this.title,
    required this.transferLabel,
    required this.amount,
    this.conversion,
    this.confirming = false,
    this.onBack,
    required this.details,
    this.error,
    required this.actionLabel,
    this.onAction,
    this.secondary,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: confirming,
          backgroundColor: context.appColors.onPrimary,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              const Gap(8),
              Text(
                transferLabel,
                textAlign: .center,
                style: context.bullType.body.copyWith(
                  color: context.appColors.textMuted,
                ),
              ),
              const Gap(4),
              BullText(
                amount,
                textAlign: .center,
                style: context.bullType.headline,
                color: context.appColors.text,
              ),
              if (conversion case final conversion?)
                Text(
                  conversion,
                  style: context.bullType.label.copyWith(
                    color: context.appColors.textMuted,
                  ),
                  textAlign: .center,
                ),
              const Gap(40),
              details,
              const Gap(24),
              if (error case final error?)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      BullText(
                        error.title,
                        style: context.bullType.body.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        color: context.appColors.error,
                        maxLines: 5,
                        textAlign: .center,
                      ),
                      const Gap(8),
                      BullText(
                        error.message,
                        style: context.bullType.body,
                        color: context.appColors.error,
                        maxLines: 5,
                        textAlign: .center,
                      ),
                      const Gap(8),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            BullButton.primary(label: actionLabel, onPressed: onAction),
            if (secondary case final secondary?) ...[
              const Gap(8),
              BullButton.secondary(
                label: secondary.label,
                onPressed: secondary.onPressed,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
