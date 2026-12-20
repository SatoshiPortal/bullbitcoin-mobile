import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/feedback/bull_refresh_scope.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_list_page.dart';

/// Shared chrome for the Electrum and Mempool server lists and service status:
/// the Field Manual top bar with a refresh action and, while [busy], a 3 px
/// progress line on its bottom edge.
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
  Widget build(BuildContext context) => BullRefreshScope.share(
    child: BullScaffold(
      appBar: _NetworkSettingsBar(
        bar: SettingsPageBar(title: title, onBack: onBack),
        busy: busy,
      ),
      body: body,
      bottomNavigationBar: bottom,
    ),
  );
}

class _NetworkSettingsBar extends StatelessWidget
    implements PreferredSizeWidget {
  static const double _progressHeight = 3;

  final SettingsPageBar bar;
  final bool? busy;

  const _NetworkSettingsBar({required this.bar, required this.busy});

  @override
  Size get preferredSize => bar.preferredSize;

  @override
  Widget build(BuildContext context) {
    if (busy != true) return bar;
    // The line lies over the bar's bottom gap: the body keeps its place and a
    // pull-to-refresh line lands on the same edge.
    return Stack(
      fit: StackFit.expand,
      children: [
        bar,
        Align(
          alignment: Alignment.bottomCenter,
          child: BullFadingLinearProgress(
            height: _progressHeight,
            trigger: true,
            backgroundColor: context.bull.surface,
            foregroundColor: context.bull.primary,
          ),
        ),
      ],
    );
  }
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
              BullNotice(
                body: message,
                tone: BullNoticeTone.error,
                tinted: true,
              ),
              const Gap(BullSpacing.md),
            ],
            BullListGroup(
              children: [
                for (final item in items)
                  ServiceStatusRow(
                    label: item.label,
                    status: item.status,
                    indicator: item.indicator,
                  ),
              ],
            ),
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
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
      child: Row(
        children: [
          BullStatusDot(
            tone: switch (indicator) {
              ServiceIndicator.online => BullStatusTone.success,
              ServiceIndicator.offline => BullStatusTone.error,
              ServiceIndicator.muted => BullStatusTone.neutral,
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: BullText(
              label,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w600,
              ),
              color: context.bull.text,
            ),
          ),
          const SizedBox(width: 12),
          BullText(
            status,
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            color: context.bull.textMuted,
          ),
        ],
      ),
    ),
  );
}

/// Server settings body: the full-width chain tabs leading the
/// pull-to-refresh content, and an optional advanced-options link at the foot.
/// The tabs sit inside the pullable so the refresh line stays on the top bar.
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
        SliverToBoxAdapter(
          child: BullTabs(
            items: chains.toList(),
            selected: selectedChain,
            onSelected: onChainSelected,
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
          sliver: SliverList.list(children: children),
        ),
      ],
      bottomChild: switch ((advancedLabel, onAdvanced)) {
        (final label?, final action?) => Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.page,
            vertical: BullSpacing.xxs,
          ),
          child: BullAdvancedOptionsLink(
            label: label,
            onPressed: action,
            bold: true,
          ),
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
  String? originLabel,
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
    originLabel: server.originLabel,
    badgeIsWarning: !server.encrypted,
    showDragHandle: server.showDragHandle,
    disabled: server.disabled,
    disabledLabel: server.disabledLabel,
    onDelete: server.onDelete,
    deleteTooltip: server.deleteTooltip,
  );
}

/// The Electrum servers of one chain (prototype `st-electrum` and
/// `st-electrum-custom`). Without a custom server the defaults are the ones
/// in use; with one, the custom servers lead and the defaults are listed as
/// unused.
class ElectrumServerListContent extends StatelessWidget {
  final String inUseTitle;
  final String intro;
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
    required this.inUseTitle,
    required this.intro,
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
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error case final widget?) ...[const Gap(BullSpacing.md), widget],
      if (custom.isEmpty) ...[
        BullSectionHeader(title: inUseTitle),
        BullListGroup(children: defaults),
        _ServerListNote(intro),
      ] else ...[
        BullSectionHeader(title: customTitle),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // TODO: migrate to onReorderItem and remove the legacy index adjustment in ElectrumSettingsBloc.
          // ignore: deprecated_member_use
          onReorder: onReorder,
          children: [
            for (final (index, row) in custom.indexed)
              DecoratedBox(
                key: row.key,
                decoration: BoxDecoration(
                  color: context.bull.background,
                  border: index == custom.length - 1
                      ? null
                      : Border(
                          bottom: BorderSide(
                            color: context.bull.outlineVariant,
                            width: BullSizes.borderHairline,
                          ),
                        ),
                ),
                child: row,
              ),
          ],
        ),
        _ServerListNote(reorderLabel),
        BullSectionHeader(title: defaultsTitle),
        BullListGroup(children: defaults),
        _ServerListNote(defaultsNotice),
      ],
      const Gap(BullSpacing.md),
    ],
  );
}

/// The mempool server of one chain (prototype `st-mempool`): the default is
/// in use until a custom server replaces it.
class MempoolServerListContent extends StatelessWidget {
  final String inUseTitle;
  final String intro;
  final String defaultTitle;
  final Widget? defaultServer;
  final String customTitle;
  final Widget? customServer;

  const MempoolServerListContent({
    super.key,
    required this.inUseTitle,
    required this.intro,
    required this.defaultTitle,
    required this.defaultServer,
    required this.customTitle,
    required this.customServer,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (customServer case final server?) ...[
        BullSectionHeader(title: customTitle),
        server,
        BullSectionHeader(title: defaultTitle),
        ?defaultServer,
      ] else ...[
        BullSectionHeader(title: inUseTitle),
        ?defaultServer,
      ],
      _ServerListNote(intro),
      const Gap(BullSpacing.md),
    ],
  );
}

/// A muted line under a server list (prototype `.one` and `.cap`).
class _ServerListNote extends StatelessWidget {
  final String text;

  const _ServerListNote(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.xs),
    child: Text(
      text,
      style: context.bullType.caption.copyWith(color: context.bull.textMuted),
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
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.sm,
        BullSpacing.page,
        BullSpacing.md,
      ),
      child: button,
    ),
  );
}
