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

final class ExchangeDeleteAccountEntry extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const ExchangeDeleteAccountEntry({
    required this.label,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullListRow(
    icon: Icons.delete_forever,
    iconColor: context.bull.error,
    title: label,
    titleColor: context.bull.error,
    density: BullListRowDensity.compact,
    onTap: onTap,
  );
}

final class ExchangeSettingsProfile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final ({String label, BullStatusTone tone})? verification;
  final VoidCallback? onTap;

  const ExchangeSettingsProfile({
    required this.title,
    required this.onTap,
    this.subtitle,
    this.verification,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullListRow(
      leading: Container(
        width: BullSizes.touchTarget,
        height: BullSizes.touchTarget,
        color: colors.surfaceContainer,
        alignment: Alignment.center,
        child: Icon(Icons.person_outline, color: colors.text),
      ),
      title: title,
      subtitle: subtitle,
      density: BullListRowDensity.tall,
      trailing: switch (verification) {
        final badge? => BullBadge(
          label: badge.label,
          uppercase: true,
          foreground: badge.tone.textColor(context),
          background: switch (badge.tone) {
            BullStatusTone.success => colors.successContainer,
            BullStatusTone.warning => colors.warningContainer,
            BullStatusTone.error => colors.errorContainer,
            BullStatusTone.neutral => colors.surfaceContainer,
          },
        ),
        null => null,
      },
      showChevron: true,
      onTap: onTap,
    );
  }
}

class ExchangeSettingsPage extends StatelessWidget {
  final String title;
  final String switchTitle;
  final String? switchSubtitle;
  final bool showSwitch;
  final bool enabled;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onBack;
  final List<ExchangeSettingsNotice> notices;
  final ExchangeSettingsAction? signIn;
  final ExchangeSettingsAction? logOut;
  final Widget? profile;
  final List<ExchangeSettingsSection> sections;
  final Widget? accountActions;
  final Widget? footer;

  const ExchangeSettingsPage({
    required this.title,
    required this.switchTitle,
    required this.switchSubtitle,
    required this.enabled,
    required this.onChanged,
    this.showSwitch = true,
    this.onBack,
    this.notices = const [],
    this.signIn,
    this.logOut,
    this.profile,
    this.sections = const [],
    this.accountActions,
    this.footer,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    footerActions: [
      if (logOut ?? signIn case final action?) _primary(action),
      for (final notice in notices) ...[
        if (notice.primary case final action?) _primary(action),
        if (notice.secondary case final action?)
          BullButton.secondary(
            label: action.label,
            onPressed: action.onPressed,
            wrapLabel: true,
          ),
      ],
      ?footer,
    ],
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSwitch)
          MergeSemantics(
            child: BullListRow(
              title: switchTitle,
              subtitle: switchSubtitle,
              density: BullListRowDensity.tall,
              trailing: BullSwitch(value: enabled, onChanged: onChanged),
            ),
          ),
        for (final notice in notices) ...[
          const Gap(BullSpacing.sm),
          Semantics(
            liveRegion: true,
            child: BullNotice(
              body: notice.message,
              tone: switch (notice.tone) {
                BullInfoTone.warning => BullNoticeTone.warning,
                BullInfoTone.info => BullNoticeTone.info,
              },
            ),
          ),
        ],
        ?profile,
        for (final section in sections) ...[
          BullSectionHeader(key: section.key, title: section.title),
          BullListGroup(
            children: [
              for (final entry in section.entries)
                BullListRow(
                  icon: entry.icon,
                  title: entry.label,
                  subtitle: entry.subtitle,
                  showChevron: true,
                  onTap: entry.onTap,
                ),
            ],
          ),
        ],
        ?accountActions,
        const Gap(BullSpacing.lg),
      ],
    ),
  );

  Widget _primary(ExchangeSettingsAction action) => BullButton.primary(
    label: action.label,
    uppercase: true,
    wrapLabel: true,
    onPressed: action.onPressed,
  );
}

final class ExchangeAccountDeletionSheet extends StatelessWidget {
  final String title;
  final String description;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  const ExchangeAccountDeletionSheet({
    required this.title,
    required this.description,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    super.key,
  });

  @override
  Widget build(BuildContext context) => _ExchangeAccountNotice(
    icon: Icons.delete_forever,
    title: title,
    description: description,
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

final class ExchangeDeletionRequestedSheet extends StatelessWidget {
  final String title;
  final String description;
  final String closeLabel;
  final VoidCallback onClose;

  const ExchangeDeletionRequestedSheet({
    required this.title,
    required this.description,
    required this.closeLabel,
    required this.onClose,
    super.key,
  });

  @override
  Widget build(BuildContext context) => _ExchangeAccountNotice(
    icon: Icons.check_circle_outline,
    title: title,
    description: description,
    actions: SizedBox(
      width: double.infinity,
      child: BullButton.secondary(
        size: BullButtonSize.small,
        label: closeLabel,
        onPressed: onClose,
      ),
    ),
  );
}

final class _ExchangeAccountNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final Widget actions;

  const _ExchangeAccountNotice({
    required this.icon,
    required this.title,
    required this.description,
    required this.actions,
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
              namesRoute: true,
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
              maxLines: 5,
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
