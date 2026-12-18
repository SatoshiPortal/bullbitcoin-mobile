import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_list_page.dart';

class PermissionConsentRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;

  const PermissionConsentRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.contentPadding,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: BullListRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      density: BullListRowDensity.tall,
      padding:
          contentPadding ??
          const EdgeInsetsDirectional.symmetric(vertical: BullSpacing.sm),
      trailing: BullSwitch(value: value, onChanged: onChanged),
    ),
  );
}

class PermissionsPage extends StatelessWidget {
  final String title;
  final List<Widget> consents;
  final Widget? backgroundTasks;
  final VoidCallback? onBack;

  const PermissionsPage({
    super.key,
    required this.title,
    this.consents = const [],
    this.backgroundTasks,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => SettingsListPage(
    onBack: onBack,
    title: title,
    rows: [
      ?backgroundTasks,
      if (backgroundTasks != null && consents.isNotEmpty)
        Divider(
          height: BullSizes.borderHairline,
          thickness: BullSizes.borderHairline,
          color: context.bull.outlineVariant,
        ),
      if (consents.isNotEmpty) BullListGroup(children: consents),
    ],
  );
}

class BackgroundPermissionsSection extends StatelessWidget {
  final String backgroundTitle;
  final String notificationsTitle;
  final String? blockedMessage;
  final String openSettingsLabel;
  final String? error;
  final bool enabled;
  final bool allowed;
  final ValueChanged<bool>? onBackgroundChanged;
  final ValueChanged<bool> onNotificationsChanged;
  final VoidCallback onOpenSettings;

  const BackgroundPermissionsSection({
    super.key,
    required this.backgroundTitle,
    required this.notificationsTitle,
    required this.enabled,
    required this.allowed,
    required this.openSettingsLabel,
    required this.onBackgroundChanged,
    required this.onNotificationsChanged,
    required this.onOpenSettings,
    this.blockedMessage,
    this.error,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullListGroup(
        children: [
          MergeSemantics(
            child: BullListRow(
              icon: Icons.notifications_none,
              title: notificationsTitle,
              trailing: BullSwitch(
                value: allowed,
                onChanged: onNotificationsChanged,
              ),
            ),
          ),
          MergeSemantics(
            child: BullListRow(
              icon: Icons.sync,
              title: backgroundTitle,
              trailing: BullSwitch(
                value: enabled,
                onChanged: onBackgroundChanged,
              ),
            ),
          ),
        ],
      ),
      if (blockedMessage case final message?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullInfoBar(
                tone: BullInfoTone.warning,
                icon: Icons.notifications_off_outlined,
                message: message,
              ),
              const Gap(BullSpacing.sm),
              BullButton.secondary(
                label: openSettingsLabel,
                onPressed: onOpenSettings,
              ),
            ],
          ),
        ),
      if (error case final message?) ...[
        const Gap(BullSpacing.sm),
        Text(
          message,
          style: context.bullType.body.copyWith(color: context.bull.error),
        ),
      ],
    ],
  );
}
