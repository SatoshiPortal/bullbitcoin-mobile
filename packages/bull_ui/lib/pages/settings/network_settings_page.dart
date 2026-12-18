import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/feedback/bull_refresh_scope.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_list_page.dart';

/// Shared chrome for the Electrum and Mempool server lists and service status.
class NetworkSettingsPage extends StatelessWidget {
  final String title;
  final String refreshLabel;
  final VoidCallback? onRefresh;
  final bool? busy;
  final Widget body;
  final Widget? bottom;
  final VoidCallback? onBack;
  final bool compactHeader;

  const NetworkSettingsPage({
    super.key,
    required this.title,
    required this.refreshLabel,
    required this.onRefresh,
    required this.body,
    this.busy,
    this.bottom,
    this.onBack,
    this.compactHeader = false,
  });

  @override
  Widget build(BuildContext context) => BullRefreshScope.share(
    child: Scaffold(
      appBar: compactHeader
          ? SettingsPageBar(
              title: title,
              onBack: onBack,
              onAction: onRefresh,
              actionIcon: Icons.refresh,
              actionTooltip: refreshLabel,
            )
          : AppBar(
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
    ),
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
  final GlobalKey<BullRefreshIndicatorState>? indicatorKey;
  final Future<void> Function() onRefresh;
  final List<ServiceStatusItemData> items;
  final String? error;
  final String? lastChecked;
  final String? outdatedMessage;
  final Widget? footer;

  const ServiceStatusBody({
    super.key,
    required this.onRefresh,
    required this.items,
    this.indicatorKey,
    this.error,
    this.lastChecked,
    this.outdatedMessage,
    this.footer,
  });

  @override
  Widget build(BuildContext context) => BullPullableBody(
    indicatorKey: indicatorKey,
    onRefresh: onRefresh,
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.page,
          vertical: BullSpacing.lg,
        ),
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
              const Gap(BullSpacing.sm),
            ],
            const Gap(BullSpacing.md),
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
            if (footer case final content?) ...[
              const Gap(BullSpacing.lg),
              BullListGroup(children: [content]),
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
  final GlobalKey<BullRefreshIndicatorState>? indicatorKey;
  final Future<void> Function() onRefresh;
  final Set<String> chains;
  final String selectedChain;
  final ValueChanged<String> onChainSelected;
  final List<Widget> children;
  final String? advancedLabel;
  final VoidCallback? onAdvanced;

  const NetworkServerBody({
    super.key,
    this.indicatorKey,
    required this.onRefresh,
    required this.chains,
    required this.selectedChain,
    required this.onChainSelected,
    required this.children,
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

class NetworkServerTile extends StatelessWidget {
  final NetworkServerTileData server;

  const NetworkServerTile({super.key, required this.server});

  @override
  Widget build(BuildContext context) => BullServerTile(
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
  );
}

class ElectrumServerListContent extends StatelessWidget {
  final String defaultsTitle;
  final List<Widget> defaults;
  final String customTitle;
  final String defaultsNotice;
  final String reorderLabel;
  final List<Widget> custom;
  final ReorderCallback onReorder;
  final Widget? error;

  const ElectrumServerListContent({
    super.key,
    required this.defaultsTitle,
    required this.defaults,
    required this.customTitle,
    required this.defaultsNotice,
    required this.reorderLabel,
    required this.custom,
    required this.onReorder,
    this.error,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _ServerListTitle(defaultsTitle),
      const SizedBox(height: 8),
      if (custom.isNotEmpty) ...[
        BullInfoCard(
          description: defaultsNotice,
          tagColor: context.bull.tertiary,
          bgColor: context.bull.tertiaryContainer,
        ),
        const SizedBox(height: 8),
      ],
      for (final server in defaults)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: server),
      if (custom.isNotEmpty) ...[
        const SizedBox(height: 16),
        _ServerListTitle(customTitle),
        const SizedBox(height: 4),
        Text(
          reorderLabel,
          style: context.bullType.label
              .copyWith(fontWeight: FontWeight.w400)
              .copyWith(color: context.bull.onSurface.withValues(alpha: 0.5)),
        ),
        const SizedBox(height: 8),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // TODO: migrate to onReorderItem and remove the legacy index adjustment in ElectrumSettingsBloc.
          // ignore: deprecated_member_use
          onReorder: onReorder,
          children: [
            for (final row in custom)
              Padding(
                key: row.key,
                padding: const EdgeInsets.only(bottom: 8),
                child: row,
              ),
          ],
        ),
      ],
      const Gap(16),
      if (error case final widget?) ...[widget, const Gap(16)],
    ],
  );
}

class MempoolServerListContent extends StatelessWidget {
  final String defaultTitle;
  final Widget? defaultServer;
  final String customTitle;
  final Widget? customServer;

  const MempoolServerListContent({
    super.key,
    required this.defaultTitle,
    required this.defaultServer,
    required this.customTitle,
    required this.customServer,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _ServerListTitle(defaultTitle),
      const SizedBox(height: 8),
      ?defaultServer,
      if (customServer case final server?) ...[
        const SizedBox(height: 16),
        _ServerListTitle(customTitle),
        const SizedBox(height: 8),
        server,
      ],
    ],
  );
}

class _ServerListTitle extends StatelessWidget {
  final String title;

  const _ServerListTitle(this.title);

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    child: Text(
      title,
      style: context.bullType.label.copyWith(
        color: context.bull.onSurface.withValues(alpha: 0.7),
      ),
    ),
  );
}

/// The add button; the server page handles its pinned bottom placement.
class NetworkAddServerButton extends StatelessWidget {
  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final bool? enabled;

  const NetworkAddServerButton({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.enabled,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticLabel,
    button: true,
    enabled: enabled,
    onTap: onPressed,
    excludeSemantics: true,
    child: BullButton.primary(
      label: label,
      iconData: Icons.add,
      iconFirst: true,
      onPressed: onPressed,
    ),
  );
}

class NetworkServerBottomBar extends StatelessWidget {
  final Widget button;

  const NetworkServerBottomBar({super.key, required this.button});

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(padding: const EdgeInsets.all(16), child: button),
  );
}

class NetworkServerListInset extends StatelessWidget {
  final Widget child;

  const NetworkServerListInset({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 16), child: child);
}
