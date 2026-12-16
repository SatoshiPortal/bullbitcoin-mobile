import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExchangeSettingsEntry = ({
  IconData icon,
  String label,
  String? subtitle,
  VoidCallback? onTap,
});

typedef ExchangeSettingsSection = ({
  Key? key,
  String title,
  List<ExchangeSettingsEntry> entries,
});

typedef ExchangeSettingsAction = ({String label, VoidCallback? onPressed});

typedef ExchangeSettingsNotice = ({
  String message,
  BullInfoTone tone,
  ExchangeSettingsAction? primary,
  ExchangeSettingsAction? secondary,
});

class ExchangeSettingsPage extends StatelessWidget {
  final String title;
  final String switchTitle;
  final String switchSubtitle;
  final bool enabled;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onBack;
  final List<ExchangeSettingsNotice> notices;
  final ExchangeSettingsAction? signIn;
  final List<ExchangeSettingsSection> sections;
  final Widget? accountActions;
  final Widget? footer;

  const ExchangeSettingsPage({
    required this.title,
    required this.switchTitle,
    required this.switchSubtitle,
    required this.enabled,
    required this.onChanged,
    this.onBack,
    this.notices = const [],
    this.signIn,
    this.sections = const [],
    this.accountActions,
    this.footer,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(BullSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MergeSemantics(
                    child: Row(
                      children: [
                        const BullIcon(Icons.currency_exchange),
                        const Gap(BullSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BullText(switchTitle, role: BullTextRole.body),
                              BullText(
                                switchSubtitle,
                                role: BullTextRole.caption,
                                color: context.bull.textMuted,
                              ),
                            ],
                          ),
                        ),
                        BullSwitch(value: enabled, onChanged: onChanged),
                      ],
                    ),
                  ),
                  for (final notice in notices) ...[
                    const Gap(BullSpacing.md),
                    Semantics(
                      liveRegion: true,
                      child: BullInfoBar(
                        message: notice.message,
                        tone: notice.tone,
                        icon: notice.tone == BullInfoTone.warning
                            ? Icons.warning_amber
                            : Icons.info_outline,
                      ),
                    ),
                    if (notice.primary case final action?) ...[
                      const Gap(BullSpacing.sm),
                      BullButton.primary(
                        label: action.label,
                        onPressed: action.onPressed,
                      ),
                    ],
                    if (notice.secondary case final action?) ...[
                      const Gap(BullSpacing.sm),
                      BullButton.secondary(
                        label: action.label,
                        onPressed: action.onPressed,
                      ),
                    ],
                  ],
                  if (signIn case final action?) ...[
                    const Gap(BullSpacing.lg),
                    BullButton.primary(
                      label: action.label,
                      onPressed: action.onPressed,
                    ),
                  ],
                  for (final section in sections) ...[
                    BullSectionHeader(key: section.key, title: section.title),
                    for (final entry in section.entries)
                      BullSettingsEntryItem(
                        icon: entry.icon,
                        title: entry.label,
                        subtitle: entry.subtitle,
                        contentPadding: EdgeInsets.zero,
                        onTap: entry.onTap,
                      ),
                  ],
                  ?accountActions,
                  if (footer case final footer?) ...[
                    const Gap(BullSpacing.lg),
                    footer,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Shared confirmation. The caller decides what to do with the result.
class ExchangeDisableSheet extends StatelessWidget {
  final String title;
  final String message;
  final String cancel;
  final String turnOff;
  final VoidCallback onCancel;
  final VoidCallback onTurnOff;

  const ExchangeDisableSheet._({
    required this.title,
    required this.message,
    required this.cancel,
    required this.turnOff,
    required this.onCancel,
    required this.onTurnOff,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required String message,
    required String cancel,
    required String turnOff,
  }) => BullBottomSheet.show<bool>(
    context: context,
    child: Builder(
      builder: (context) => ExchangeDisableSheet._(
        title: title,
        message: message,
        cancel: cancel,
        turnOff: turnOff,
        onCancel: () => Navigator.of(context).pop(false),
        onTurnOff: () => Navigator.of(context).pop(true),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    namesRoute: true,
    label: title,
    explicitChildNodes: true,
    child: BullSheetContent(
      title: title,
      body: Padding(
        padding: const EdgeInsets.only(bottom: BullSpacing.lg),
        child: BullText(message),
      ),
      footer: BullActionStack(
        primary: BullStackAction(label: turnOff, onPressed: onTurnOff),
        secondary: [BullStackAction(label: cancel, onPressed: onCancel)],
      ),
    ),
  );
}
