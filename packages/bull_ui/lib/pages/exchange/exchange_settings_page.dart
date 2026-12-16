import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExchangeSettingsEntry = ({
  IconData icon,
  String label,
  VoidCallback? onTap,
});

class ExchangeSettingsPage extends StatelessWidget {
  final String title;
  final List<ExchangeSettingsEntry> entries;
  final Widget accountActions;
  final VoidCallback? onBack;

  const ExchangeSettingsPage({
    required this.title,
    required this.entries,
    required this.accountActions,
    this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // A route nested under the settings route, whose page is always
        // under it: the router's own pop is this screen's Back.
        automaticallyImplyLeading: true,
        leading: onBack == null ? null : BackButton(onPressed: onBack),
        title: Text(title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                ExchangeSettingsRows(entries: entries),
                accountActions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class ExchangeSettingsRows extends StatelessWidget {
  final List<ExchangeSettingsEntry> entries;

  const ExchangeSettingsRows({required this.entries, super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final entry in entries)
        BullSettingsEntryItem(
          icon: entry.icon,
          title: entry.label,
          onTap: entry.onTap,
        ),
    ],
  );
}

/// Content of the account confirmation; the caller presents and dismisses it.
final class ExchangeAccountConfirmationSheet extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final int descriptionMaxLines;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const ExchangeAccountConfirmationSheet({
    required this.icon,
    required this.title,
    required this.description,
    required this.descriptionMaxLines,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ExchangeAccountNotice(
    icon: icon,
    title: title,
    description: description,
    descriptionMaxLines: descriptionMaxLines,
    actions: Row(
      children: [
        Expanded(
          child: BullButton.secondary(
            size: BullButtonSize.small,
            label: cancelLabel,
            onPressed: onCancel,
          ),
        ),
        const Gap(BullSpacing.sm),
        Expanded(
          child: BullButton.primary(
            size: BullButtonSize.small,
            label: confirmLabel,
            onPressed: onConfirm,
          ),
        ),
      ],
    ),
  );
}

final class ExchangeAccountNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final int descriptionMaxLines;
  final Widget actions;

  const ExchangeAccountNotice({
    required this.icon,
    required this.title,
    required this.description,
    required this.descriptionMaxLines,
    required this.actions,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(BullSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Gap(BullSpacing.lg),
            BullIcon(icon, size: BullSpacing.xxl, color: colors.primary),
            const Gap(BullSpacing.md),
            Semantics(
              header: true,
              child: BullText(
                title,
                role: BullTextRole.subtitle,
                fontWeight: FontWeight.bold,
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(BullSpacing.xs),
            BullText(
              description,
              role: BullTextRole.body,
              color: colors.secondary.withValues(alpha: 0.7),
              textAlign: TextAlign.center,
              maxLines: descriptionMaxLines,
              overflow: TextOverflow.ellipsis,
            ),
            const Gap(BullSpacing.lg),
            actions,
          ],
        ),
      ),
    );
  }
}
