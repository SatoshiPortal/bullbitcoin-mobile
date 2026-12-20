import 'package:bull_ui/app_theme.dart';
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

  Widget _sectionTitle(BuildContext context, String title) => BullText(
    title,
    style: context.bullType.label,
    color: context.appColors.secondary,
  );

  Widget _label(BuildContext context, String text) => Expanded(
    child: BullText(
      text,
      style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
    ),
  );

  Widget _switchRow(BuildContext context, PayjoinSwitchData data) =>
      MergeSemantics(
        child: Row(
          children: [
            _label(context, data.label),
            BullSwitch(value: data.enabled, onChanged: data.onChanged),
          ],
        ),
      );

  Widget _link(BuildContext context, String label, VoidCallback onTap) =>
      BullBorderedTile(
        onTap: onTap,
        child: Row(
          children: [_label(context, label), const Icon(Icons.chevron_right)],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionTitle(context, usersTitle),
            const Gap(8),
            for (final data in users) _switchRow(context, data),
            const Gap(24),
            _sectionTitle(context, exchangeTitle),
            const Gap(8),
            for (final data in exchange) _switchRow(context, data),
            const Gap(24),
            _link(context, disclaimerLabel, onDisclaimer),
            if (onAdvanced case final open?) ...[
              const Gap(16),
              _link(context, advancedLabel, open),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Passive Payjoin privacy disclosure shared by settings, receive, and atlas.
class PayjoinDisclaimerContent extends StatelessWidget {
  final String title;
  final String privacyGainExplanation;
  final String directoryLeakExplanation;
  final String okLabel;
  final VoidCallback onAccept;

  const PayjoinDisclaimerContent({
    super.key,
    required this.title,
    required this.privacyGainExplanation,
    required this.directoryLeakExplanation,
    required this.okLabel,
    required this.onAccept,
  });

  static Future<bool?> show({
    required BuildContext context,
    required String title,
    required String privacyGainExplanation,
    required String directoryLeakExplanation,
    required String okLabel,
    required void Function(BuildContext) onAccept,
  }) => BullDialog.show<bool>(
    context: context,
    isDismissible: false,
    builder: (dialogContext) => PayjoinDisclaimerContent(
      title: title,
      privacyGainExplanation: privacyGainExplanation,
      directoryLeakExplanation: directoryLeakExplanation,
      okLabel: okLabel,
      onAccept: () => onAccept(dialogContext),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final typography = context.bullType;
    final paragraph = typography.body.copyWith(color: colors.textSecondary);
    // Prototype `.dialog`: a display heading, two body paragraphs and one
    // full-width primary action.
    return PopScope(
      canPop: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: typography.sheetTitle.copyWith(color: colors.text),
            ),
          ),
          const Gap(BullSpacing.xs),
          Text(privacyGainExplanation, style: paragraph),
          const Gap(BullSpacing.xs),
          Text(directoryLeakExplanation, style: paragraph),
          const Gap(BullSpacing.page),
          BullButton.primary(
            label: okLabel,
            uppercase: true,
            onPressed: onAccept,
          ),
        ],
      ),
    );
  }
}
