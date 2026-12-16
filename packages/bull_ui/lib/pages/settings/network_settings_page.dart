import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Shared chrome for the Electrum and Mempool server lists and service status.
class NetworkSettingsPage extends StatelessWidget {
  final String title;
  final String refreshLabel;
  final VoidCallback? onRefresh;
  final bool? busy;
  final Widget body;
  final Widget? bottom;
  final VoidCallback? onBack;

  const NetworkSettingsPage({
    super.key,
    required this.title,
    required this.refreshLabel,
    required this.onRefresh,
    required this.body,
    this.busy,
    this.bottom,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
      actions: [
        IconButton(
          tooltip: refreshLabel,
          icon: const Icon(Icons.refresh),
          style: IconButton.styleFrom(
            fixedSize: const Size.square(48),
            visualDensity: VisualDensity.standard,
          ),
          onPressed: onRefresh,
        ),
      ],
      bottom: busy == null
          ? null
          : PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: busy == true
                  ? BullFadingLinearProgress(
                      height: 3,
                      trigger: true,
                      backgroundColor: context.bull.surface,
                      foregroundColor: context.bull.primary,
                    )
                  : const SizedBox(height: 3),
            ),
    ),
    body: body,
    bottomNavigationBar: bottom,
  );
}

enum ServiceIndicator { online, offline, muted }

typedef ServiceStatusItemData = ({
  String label,
  String status,
  ServiceIndicator indicator,
});

/// Pull-to-refresh body shared by the service status screen and web atlas.
class ServiceStatusBody extends StatelessWidget {
  final GlobalKey<RefreshIndicatorState>? indicatorKey;
  final Future<void> Function() onRefresh;
  final List<ServiceStatusItemData> items;
  final String? error;
  final String? lastChecked;
  final String? outdatedMessage;

  const ServiceStatusBody({
    super.key,
    required this.onRefresh,
    required this.items,
    this.indicatorKey,
    this.error,
    this.lastChecked,
    this.outdatedMessage,
  });

  @override
  Widget build(BuildContext context) => BullPullableBody(
    indicatorKey: indicatorKey,
    onRefresh: onRefresh,
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        sliver: SliverList.list(
          children: [
            if (error case final message?) ...[
              BullText(
                message,
                style: context.bullType.body,
                color: context.bull.error,
              ),
              const SizedBox(height: 16),
            ],
            for (final item in items) ...[
              ServiceStatusRow(
                label: item.label,
                status: item.status,
                indicator: item.indicator,
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (lastChecked case final checked?)
                  BullText(
                    checked,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                    ),
                    color: context.bull.onSurfaceVariant,
                  ),
              ],
            ),
            if (outdatedMessage case final outdated?) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  BullText(
                    outdated,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                    ),
                    color: context.bull.warning,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class ServiceStatusRow extends StatelessWidget {
  final String label;
  final String status;
  final ServiceIndicator indicator;

  const ServiceStatusRow({
    super.key,
    required this.label,
    required this.status,
    required this.indicator,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: .circle,
          color: switch (indicator) {
            ServiceIndicator.online => context.bull.success,
            ServiceIndicator.offline => context.bull.error,
            ServiceIndicator.muted => context.bull.textMuted,
          },
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: BullText(
          label,
          style: context.bullType.body,
          color: context.bull.onSurface,
        ),
      ),
      const SizedBox(width: 12),
      BullText(
        status,
        style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
        color: context.bull.onSurfaceVariant,
      ),
    ],
  );
}

/// Pull-to-refresh server settings body with chain switcher, content children,
/// and optional advanced-options link.
class NetworkServerBody extends StatelessWidget {
  final GlobalKey<RefreshIndicatorState>? indicatorKey;
  final Future<void> Function() onRefresh;
  final Set<String> chains;
  final String selectedChain;
  final ValueChanged<String> onChainSelected;
  final List<Widget> children;
  final String? advancedLabel;
  final VoidCallback? onAdvanced;

  const NetworkServerBody({
    super.key,
    required this.onRefresh,
    required this.chains,
    required this.selectedChain,
    required this.onChainSelected,
    required this.children,
    this.indicatorKey,
    this.advancedLabel,
    this.onAdvanced,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: BullPullableBody(
      indicatorKey: indicatorKey,
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(
            children: [
              BullSegmented(
                height: 48,
                fitLabels: true,
                items: chains,
                initialValue: selectedChain,
                onSelected: onChainSelected,
              ),
              ...children,
            ],
          ),
        ),
      ],
      bottomChild: switch ((advancedLabel, onAdvanced)) {
        (final label?, final action?) => Padding(
          padding: const EdgeInsets.all(16),
          child: BullAdvancedOptionsLink(label: label, onPressed: action),
        ),
        _ => null,
      },
    ),
  );
}

enum NetworkServerStatus { online, offline, checking, unknown }

typedef NetworkServerTileData = ({
  String title,
  NetworkServerStatus status,
  String statusLabel,
  bool encrypted,
  String badgeLabel,
  bool showDragHandle,
  bool disabled,
  String disabledLabel,
  VoidCallback? onDelete,
  String? deleteTooltip,
});

/// Titled list of server entries inside [NetworkServerBody].
class NetworkServerSection extends StatelessWidget {
  final String title;
  final List<NetworkServerTileData> servers;
  final List<Widget> items;

  const NetworkServerSection({
    super.key,
    required this.title,
    this.servers = const [],
    this.items = const [],
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Gap(16),
      Semantics(
        container: true,
        header: true,
        child: Text(
          title,
          style: context.bullType.label.copyWith(
            color: context.bull.onSurface.withValues(alpha: 0.7),
          ),
        ),
      ),
      const Gap(8),
      for (final server in servers) ...[
        BullServerTile(
          title: server.title,
          statusColor: switch (server.status) {
            NetworkServerStatus.online => context.bull.success,
            NetworkServerStatus.offline => context.bull.warning,
            NetworkServerStatus.checking ||
            NetworkServerStatus.unknown => context.bull.textMuted,
          },
          statusLabel: server.statusLabel,
          badgeLabel: server.badgeLabel,
          badgeIsWarning: !server.encrypted,
          showDragHandle: server.showDragHandle,
          disabled: server.disabled,
          disabledLabel: server.disabledLabel,
          onDelete: server.onDelete,
          deleteTooltip: server.deleteTooltip,
        ),
        const Gap(8),
      ],
      ...items,
    ],
  );
}

/// Pinned bottom button to add a custom server.
class NetworkAddServerButton extends StatelessWidget {
  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;

  const NetworkAddServerButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Semantics(
        label: semanticLabel,
        button: true,
        enabled: onPressed != null,
        onTap: onPressed,
        excludeSemantics: true,
        child: BullButton.primary(
          label: label,
          iconData: Icons.add,
          iconFirst: true,
          onPressed: onPressed,
        ),
      ),
    ),
  );
}
