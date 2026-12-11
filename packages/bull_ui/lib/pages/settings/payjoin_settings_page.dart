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
