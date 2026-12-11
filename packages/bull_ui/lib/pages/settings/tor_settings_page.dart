import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class TorSettingsPage extends StatelessWidget {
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: SafeArea(child: panel),
  );
}

class TorProxySection extends StatelessWidget {
  final String proxyTitle;
  final String proxyDescription;
  final String learnLabel;
  final String portTitle;
  final String port;
  final bool useProxy;
  final ValueChanged<bool> onProxyChanged;
  final VoidCallback onLearn;
  final VoidCallback onPort;
  final Widget? externalStatus;
  final String embeddedTitle;
  final String embeddedDescription;
  final Widget embeddedTransport;
  final Widget embeddedStatus;

  const TorProxySection({
    super.key,
    required this.proxyTitle,
    required this.proxyDescription,
    required this.learnLabel,
    required this.portTitle,
    required this.port,
    required this.useProxy,
    required this.onProxyChanged,
    required this.onLearn,
    required this.onPort,
    this.externalStatus,
    required this.embeddedTitle,
    required this.embeddedDescription,
    required this.embeddedTransport,
    required this.embeddedStatus,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      BullSettingsEntryItem(
        icon: Icons.security,
        title: proxyTitle,
        trailing: Semantics(
          label: proxyTitle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Switch(value: useProxy, onChanged: onProxyChanged),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          proxyDescription,
          style: context.bullType.label
              .copyWith(fontWeight: FontWeight.w400)
              .copyWith(color: context.bull.onSurface.withValues(alpha: 0.7)),
        ),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: BullInlineTextButton(
            onPressed: onLearn,
            child: BullText(
              learnLabel,
              style: context.bullType.label,
              color: context.bull.primary,
            ),
          ),
        ),
      ),
      const Gap(8),
      Card(
        child: BullSettingsEntryItem(
          icon: Icons.settings_ethernet,
          title: portTitle,
          trailing: Text(
            port,
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
          ),
          onTap: onPort,
        ),
      ),
      if (externalStatus case final status?) ...[const Gap(16), status],
      if (!useProxy) ...[
        const Gap(24),
        BullInfoCard(
          title: embeddedTitle,
          description: embeddedDescription,
          bgColor: context.bull.tertiaryContainer,
          tagColor: context.bull.tertiary,
        ),
        const Gap(16),
        embeddedTransport,
        const Gap(16),
        embeddedStatus,
      ],
    ],
  );
}
