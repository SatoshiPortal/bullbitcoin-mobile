import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';

/// The receive amount step, shared by the Lightning entry and amount routes.
class ReceiveAmountView extends StatelessWidget {
  const ReceiveAmountView({
    super.key,
    required this.amountLabel,
    required this.amountInput,
    required this.advancedSettings,
    required this.continueLabel,
    required this.onContinue,
    this.limits,
    this.limitWarning,
    this.settlement,
    this.failure,
  });

  final String amountLabel;
  final Widget amountInput;
  final Widget advancedSettings;
  final String continueLabel;
  final VoidCallback? onContinue;
  final String? limits;
  final String? limitWarning;
  final String? settlement;
  final String? failure;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(amountLabel, style: context.bullType.body),
              const Gap(6),
              amountInput,
              const Gap(12),
              if (limits case final label?)
                Text(
                  label,
                  style: context.bullType.label.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
              if (limitWarning case final label?)
                Text(
                  label,
                  style: context.bullType.label.copyWith(
                    color: context.appColors.error,
                  ),
                ),
              if (settlement case final label?) ...[
                const Gap(12),
                Text(
                  label,
                  style: context.bullType.label.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
              ],
              if (failure case final label?)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    label,
                    style: context.bullType.body.copyWith(
                      color: context.appColors.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: advancedSettings,
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BullButton.primary(label: continueLabel, onPressed: onContinue),
            ],
          ),
        ),
      ),
    ],
  );
}
