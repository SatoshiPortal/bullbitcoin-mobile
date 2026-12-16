import 'package:bull_ui/bull_ui.dart';

typedef TorStatusActionData = ({String label, VoidCallback onPressed});

typedef TorStatusData = ({
  IconData icon,
  BullStatusTone tone,
  String title,
  String description,
  TorStatusActionData? action,
});

typedef TorRowData = ({String title, String? subtitle, VoidCallback onTap});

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
  final Widget? status;
  final TorStatusData? statusData;
  final String settingsTitle;
  final TorRowData proxy;
  final TorRowData? advanced;
  final String routingNote;

  const TorSettingsContent({
    super.key,
    required this.connectionTitle,
    this.status,
    this.statusData,
    required this.settingsTitle,
    required this.proxy,
    this.advanced,
    required this.routingNote,
  }) : assert(status != null || statusData != null);

  Widget _buildStatus() {
    if (status case final widget?) return widget;
    final data = statusData;
    if (data == null) return const SizedBox.shrink();
    return BullStatusBlock(
      icon: data.icon,
      tone: data.tone,
      title: data.title,
      description: data.description,
      action: switch (data.action) {
        final action? => BullButton.secondary(
          label: action.label,
          uppercase: true,
          onPressed: action.onPressed,
        ),
        null => null,
      },
    );
  }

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
      _buildStatus(),
      const Gap(BullSpacing.sm),
      BullSectionHeader(title: settingsTitle, showDivider: true),
      BullListGroup(
        children: [
          BullListRow(
            title: proxy.title,
            subtitle: proxy.subtitle,
            onTap: proxy.onTap,
          ),
          if (advanced case final row?)
            BullListRow(
              title: row.title,
              subtitle: row.subtitle,
              onTap: row.onTap,
            ),
        ],
      ),
      const Gap(BullSpacing.md),
      Text(
        routingNote,
        style: context.bullType.caption.copyWith(color: context.bull.textMuted),
      ),
    ],
  );
}

/// Bottom sheet for choosing between embedded Tor and an external proxy.
final class TorProxySheet extends StatefulWidget {
  final String title;
  final String embeddedLabel;
  final String externalLabel;
  final String portTitle;
  final String portSubtitle;
  final VoidCallback onEditPort;
  final String helpTitle;
  final String learnAboutOrbotLabel;
  final VoidCallback onLearnAboutOrbot;
  final String orbotVpnNote;
  final String saveLabel;
  final bool initialExternal;
  final ValueChanged<bool> onSave;

  const TorProxySheet({
    super.key,
    required this.title,
    required this.embeddedLabel,
    required this.externalLabel,
    required this.portTitle,
    required this.portSubtitle,
    required this.onEditPort,
    required this.helpTitle,
    required this.learnAboutOrbotLabel,
    required this.onLearnAboutOrbot,
    required this.orbotVpnNote,
    required this.saveLabel,
    required this.initialExternal,
    required this.onSave,
  });

  @override
  State<TorProxySheet> createState() => _TorProxySheetState();
}

final class _TorProxySheetState extends State<TorProxySheet> {
  late bool _external = widget.initialExternal;

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: widget.title,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullPickerRow(
          label: widget.embeddedLabel,
          selected: !_external,
          onPressed: () => setState(() => _external = false),
        ),
        BullPickerRow(
          label: widget.externalLabel,
          selected: _external,
          onPressed: () => setState(() => _external = true),
        ),
        BullListRow(
          title: widget.portTitle,
          subtitle: widget.portSubtitle,
          onTap: widget.onEditPort,
        ),
        BullSectionHeader(
          title: widget.helpTitle,
          actionLabel: widget.learnAboutOrbotLabel,
          onAction: widget.onLearnAboutOrbot,
        ),
        Text(
          widget.orbotVpnNote,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
        const Gap(BullSpacing.md),
      ],
    ),
    footer: BullButton.primary(
      label: widget.saveLabel,
      uppercase: true,
      onPressed: () => widget.onSave(_external),
    ),
  );
}
