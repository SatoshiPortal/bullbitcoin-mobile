import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef PayjoinSwitchData = ({
  String label,
  bool enabled,
  ValueChanged<bool>? onChanged,
});

class PayjoinSettingsPage extends StatelessWidget {
  final String title;
  final String usersTitle;
  final String exchangeTitle;
  final List<PayjoinSwitchData> users;
  final List<PayjoinSwitchData> exchange;
  final String disclaimerLabel;
  final VoidCallback onDisclaimer;
  final String advancedLabel;
  final VoidCallback? onAdvanced;
  final VoidCallback? onBack;

  const PayjoinSettingsPage({
    super.key,
    required this.title,
    required this.usersTitle,
    required this.exchangeTitle,
    required this.users,
    required this.exchange,
    required this.disclaimerLabel,
    required this.onDisclaimer,
    required this.advancedLabel,
    this.onAdvanced,
    this.onBack,
  });

  Widget _switchRow(PayjoinSwitchData data) => BullListRow(
    title: data.label,
    trailing: BullSwitch(
      value: data.enabled,
      onChanged: data.onChanged,
      semanticLabel: data.label,
    ),
  );

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullSectionHeader(title: usersTitle),
        BullListGroup(children: [for (final data in users) _switchRow(data)]),
        BullSectionHeader(title: exchangeTitle),
        BullListGroup(
          children: [for (final data in exchange) _switchRow(data)],
        ),
        const Gap(BullSpacing.md),
        BullListGroup(
          children: [
            BullListRow(title: disclaimerLabel, onTap: onDisclaimer),
            if (onAdvanced case final open?)
              BullListRow(title: advancedLabel, onTap: open),
          ],
        ),
        const Gap(BullSpacing.lg),
      ],
    ),
  );
}

/// Passive Payjoin privacy disclosure shared by settings, receive, and atlas.
class PayjoinDisclaimerContent extends StatelessWidget {
  final String title;
  final String privacyGainExplanation;
  final String directoryLeakExplanation;
  final String? cancelLabel;
  final String okLabel;
  final VoidCallback? onCancel;
  final VoidCallback onAccept;

  const PayjoinDisclaimerContent({
    super.key,
    required this.title,
    required this.privacyGainExplanation,
    required this.directoryLeakExplanation,
    this.cancelLabel,
    required this.okLabel,
    this.onCancel,
    required this.onAccept,
  });

  static Future<bool?> show({
    required BuildContext context,
    required String title,
    required String privacyGainExplanation,
    required String directoryLeakExplanation,
    String? cancelLabel,
    required String okLabel,
    required void Function(BuildContext) onAccept,
  }) => BullBottomSheet.show<bool>(
    context: context,
    child: Builder(
      builder: (sheetContext) => PayjoinDisclaimerContent(
        title: title,
        privacyGainExplanation: privacyGainExplanation,
        directoryLeakExplanation: directoryLeakExplanation,
        cancelLabel: cancelLabel,
        okLabel: okLabel,
        onCancel: () => Navigator.of(sheetContext).pop(false),
        onAccept: () => onAccept(sheetContext),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final typography = context.bullType;
    final paragraph = typography.body.copyWith(color: colors.textSecondary);
    final cancel =
        cancelLabel ?? MaterialLocalizations.of(context).cancelButtonLabel;
    return BullSheetContent(
      title: title,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(privacyGainExplanation, style: paragraph),
          const Gap(BullSpacing.xs),
          Text(directoryLeakExplanation, style: paragraph),
        ],
      ),
      footer: Row(
        children: [
          Expanded(
            child: BullButton.secondary(
              label: cancel,
              uppercase: true,
              onPressed: onCancel ?? () => Navigator.of(context).pop(false),
            ),
          ),
          const Gap(BullSpacing.sm),
          Expanded(
            child: BullButton.primary(
              label: okLabel,
              uppercase: true,
              onPressed: onAccept,
            ),
          ),
        ],
      ),
    );
  }
}
