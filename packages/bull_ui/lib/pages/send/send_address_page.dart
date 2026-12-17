import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SendAddressPage extends StatelessWidget {
  final String title;
  final List<String> stepLabels;
  final String Function(int, String) stepSemanticLabel;
  final bool loading;
  final Widget recipient;
  final Widget additionalRecipients;
  final Widget errors;
  final String settingsLabel;
  final VoidCallback? onSettings;
  final Widget footer;
  final VoidCallback onBack;

  const SendAddressPage({
    super.key,
    required this.title,
    required this.stepLabels,
    required this.stepSemanticLabel,
    required this.loading,
    required this.recipient,
    required this.additionalRecipients,
    required this.errors,
    required this.settingsLabel,
    required this.onSettings,
    required this.footer,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.appColors.background,
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        title: title,
        color: context.appColors.background,
        onBack: onBack,
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          BullFadingLinearProgress(
            height: 3,
            trigger: loading,
            backgroundColor: context.appColors.onSecondary,
            foregroundColor: context.appColors.primary,
          ),
          BullStepBar(
            labels: stepLabels,
            currentStep: 0,
            semanticLabel: stepSemanticLabel,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [recipient, additionalRecipients, errors],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              children: [
                if (onSettings case final settings?
                    when MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                  BullSettingsEntryTile(
                    label: settingsLabel,
                    onPressed: settings,
                  ),
                  const Gap(16),
                ],
                footer,
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class SendAddressInput extends StatelessWidget {
  final String? label;
  final String value;
  final bool enabled;
  final String hint;
  final ValueChanged<String> onInput;
  final String pasteLabel;
  final String scanLabel;
  final String clearLabel;
  final VoidCallback onPaste;
  final VoidCallback onScan;
  final Widget? validAddress;
  final String? error;
  final String kind;

  const SendAddressInput({
    super.key,
    required this.label,
    required this.value,
    required this.enabled,
    required this.hint,
    required this.onInput,
    required this.pasteLabel,
    required this.scanLabel,
    required this.clearLabel,
    required this.onPaste,
    required this.onScan,
    required this.validAddress,
    required this.error,
    required this.kind,
  });

  @override
  Widget build(BuildContext context) => BullPaymentDestinationInput(
    label: label,
    value: value,
    enabled: enabled,
    hint: hint,
    onChanged: onInput,
    onCommitted: onInput,
    pasteLabel: pasteLabel,
    scanLabel: scanLabel,
    clearLabel: clearLabel,
    onClear: () => onInput(''),
    onPaste: onPaste,
    onScan: onScan,
    validAddress: validAddress,
    error: error,
    kind: kind,
  );
}

class SendAddressContinue extends StatelessWidget {
  final String label;
  final VoidCallback? onContinue;

  const SendAddressContinue({
    super.key,
    required this.label,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) =>
      BullButton.primary(label: label, onPressed: onContinue);
}
