import 'package:bull_ui/bull_ui.dart';

final class TorSettingsPage extends StatelessWidget {
  final String title;
  final Widget panel;
  final VoidCallback? onBack;

  const TorSettingsPage({
    super.key,
    required this.title,
    required this.panel,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    collapsingTitle: title,
    onBack: onBack ?? () => Navigator.maybePop(context),
    resizeToAvoidBottomInset: false,
    body: panel,
  );
}

/// Tor settings content shared by the full page, modal, and web atlas.
final class TorSettingsContent extends StatelessWidget {
  final String connectionTitle;
  final Widget status;
  final String settingsTitle;
  final BullListRow proxy;
  final BullListRow? advanced;
  final String routingNote;

  const TorSettingsContent({
    super.key,
    required this.connectionTitle,
    required this.status,
    required this.settingsTitle,
    required this.proxy,
    this.advanced,
    required this.routingNote,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullSectionHeader(
        title: connectionTitle,
        padding: const EdgeInsets.only(bottom: BullSpacing.xs),
        showDivider: true,
      ),
      const Gap(BullSpacing.md),
      status,
      const Gap(BullSpacing.sm),
      BullSectionHeader(title: settingsTitle, showDivider: true),
      BullListGroup(children: [proxy, ?advanced]),
      const Gap(BullSpacing.md),
      Text(
        routingNote,
        style: context.bullType.caption.copyWith(color: context.bull.textMuted),
      ),
    ],
  );
}
