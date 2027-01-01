import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/network_localizations.dart';

/// Shared chrome for the Electrum and Mempool server lists and service status:
/// the Field Manual top bar with pull-to-refresh scope and, while [busy], a
/// 3 px progress line on its bottom edge.
class NetworkSettingsPage extends StatelessWidget {
  final String Function(NetworkLocalizations copy)? copyTitle;
  final String? title;
  final bool? busy;
  final Widget body;
  final Widget? bottom;
  final VoidCallback? onBack;

  /// A page titled by its caller, such as the service status screen.
  const NetworkSettingsPage({
    super.key,
    required String this.title,
    required this.body,
    this.busy,
    this.bottom,
    this.onBack,
  }) : copyTitle = null;

  /// The Electrum server list, titled with the page's own copy.
  const NetworkSettingsPage.electrum({
    super.key,
    required this.body,
    required this.busy,
    required this.bottom,
    required this.onBack,
  }) : title = null,
       copyTitle = _electrumTitle;

  /// The Mempool server list, titled with the page's own copy.
  const NetworkSettingsPage.mempool({
    super.key,
    required this.body,
    required this.busy,
    required this.bottom,
    required this.onBack,
  }) : title = null,
       copyTitle = _mempoolTitle;

  static String _electrumTitle(NetworkLocalizations copy) => copy.electrumTitle;

  static String _mempoolTitle(NetworkLocalizations copy) =>
      copy.mempoolSettingsTitle;

  @override
  Widget build(BuildContext context) => BullRefreshIndicator.shareProgress(
    child: BullScaffold(
      appBar: _NetworkSettingsBar(
        bar: SettingsPageBar(
          title:
              title ?? copyTitle?.call(NetworkLocalizations.of(context)) ?? '',
          onBack: onBack,
        ),
        busy: busy,
      ),
      body: body,
      bottomNavigationBar: bottom,
    ),
  );
}

class _NetworkSettingsBar extends StatelessWidget
    implements PreferredSizeWidget {
  final SettingsPageBar bar;
  final bool? busy;

  const _NetworkSettingsBar({required this.bar, required this.busy});

  @override
  Size get preferredSize => bar.preferredSize;

  @override
  Widget build(BuildContext context) {
    if (busy == null) return bar;
    // The line lies over the bar's bottom edge: the body keeps its place and a
    // pull-to-refresh line lands on the same edge.
    return Stack(
      fit: StackFit.expand,
      children: [
        bar,
        Align(
          alignment: Alignment.bottomCenter,
          child: BullFadingLinearProgress(trigger: busy ?? false),
        ),
      ],
    );
  }
}

enum ServiceIndicator { online, offline, muted }

enum ServiceStatusKind {
  internet,
  bitcoin,
  liquid,
  payjoin,
  prices,
  mempool,
  silentPayments,
  tor,
  recoverBull,
}

enum ServiceAvailability { online, offline, unknown, disabled, loginRefused }

/// The localized presentation shared by the service status route and atlas.
class ServiceStatusPage extends StatelessWidget {
  final GlobalKey<BullRefreshIndicatorState>? indicatorKey;
  final Future<void> Function() onRefresh;
  final Map<ServiceStatusKind, ServiceAvailability> services;
  final VoidCallback? onBack;
  final VoidCallback? onOpenLogs;
  final String? logsLabel;
  final String? error;
  final String? checkedTime;

  const ServiceStatusPage({
    super.key,
    this.indicatorKey,
    required this.onRefresh,
    required this.services,
    this.onBack,
    this.onOpenLogs,
    this.logsLabel,
    this.error,
    this.checkedTime,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    final time = checkedTime;
    return NetworkSettingsPage(
      title: copy.statusCheckTitle,
      onBack: onBack,
      body: ServiceStatusBody(
        indicatorKey: indicatorKey,
        onRefresh: onRefresh,
        error: error,
        loginMessage: services.containsValue(ServiceAvailability.loginRefused)
            ? copy.statusCheckServerLogin
            : null,
        items: [
          for (final entry in services.entries)
            (
              label: switch (entry.key) {
                ServiceStatusKind.internet =>
                  copy.statusCheckInternetConnection,
                ServiceStatusKind.bitcoin => copy.statusCheckBitcoinElectrum,
                ServiceStatusKind.liquid => copy.statusCheckLiquidElectrum,
                ServiceStatusKind.payjoin => copy.statusCheckPayjoin,
                ServiceStatusKind.prices => copy.statusCheckPricer,
                ServiceStatusKind.mempool => copy.statusCheckMempool,
                ServiceStatusKind.silentPayments =>
                  copy.statusCheckSilentPayments,
                ServiceStatusKind.tor => copy.statusCheckTor,
                ServiceStatusKind.recoverBull => copy.statusCheckRecoverBull,
              },
              status: switch (entry.value) {
                ServiceAvailability.online => copy.statusCheckOnline,
                ServiceAvailability.offline ||
                ServiceAvailability.loginRefused => copy.statusCheckOffline,
                ServiceAvailability.unknown => copy.statusCheckUnknown,
                ServiceAvailability.disabled => copy.statusCheckDisabled,
              },
              indicator: switch (entry.value) {
                ServiceAvailability.online => ServiceIndicator.online,
                ServiceAvailability.offline ||
                ServiceAvailability.loginRefused => ServiceIndicator.offline,
                ServiceAvailability.unknown ||
                ServiceAvailability.disabled => ServiceIndicator.muted,
              },
            ),
        ],
        lastChecked: time == null ? null : copy.statusCheckLastChecked(time),
        outdatedMessage: error != null && time != null
            ? copy.statusCheckResultsMayBeOutdated
            : null,
        footer: onOpenLogs == null
            ? null
            : SettingsListRow(
                title: logsLabel ?? copy.logSettingsLogsTitle,
                icon: Icons.article_outlined,
                onTap: onOpenLogs,
              ),
      ),
    );
  }
}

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
  final String? loginMessage;
  final String? lastChecked;
  final String? outdatedMessage;
  final Widget? footer;

  const ServiceStatusBody({
    super.key,
    required this.onRefresh,
    required this.items,
    this.indicatorKey,
    this.error,
    this.loginMessage,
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
            for (final message in [?error, ?loginMessage]) ...[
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
  Widget build(BuildContext context) => BullListRow(
    leading: BullStatusDot(
      tone: switch (indicator) {
        ServiceIndicator.online => BullStatusTone.success,
        ServiceIndicator.offline => BullStatusTone.error,
        ServiceIndicator.muted => BullStatusTone.neutral,
      },
    ),
    title: label,
    value: status,
    density: BullListRowDensity.compact,
  );
}

/// Server settings body: the full-width chain tabs leading the
/// pull-to-refresh content, and an optional advanced-options link at the foot.
/// The tabs sit inside the pullable so the refresh line stays on the top bar.
class NetworkServerBody extends StatelessWidget {
  final GlobalKey<BullRefreshIndicatorState>? indicatorKey;
  final Future<void> Function() onRefresh;
  final NetworkChain selectedChain;
  final ValueChanged<NetworkChain> onChainSelected;
  final List<Widget> children;
  final VoidCallback? onAdvanced;

  const NetworkServerBody({
    super.key,
    this.indicatorKey,
    required this.onRefresh,
    required this.selectedChain,
    required this.onChainSelected,
    required this.children,
    required this.onAdvanced,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    final labels = {
      NetworkChain.bitcoin: copy.electrumNetworkBitcoin,
      NetworkChain.liquid: copy.electrumNetworkLiquid,
    };
    return SafeArea(
      child: BullPullableBody(
        indicatorKey: indicatorKey,
        onRefresh: onRefresh,
        slivers: [
          SliverToBoxAdapter(
            child: BullTabs(
              items: labels.values.toList(),
              selected: labels[selectedChain] ?? '',
              onSelected: (label) {
                for (final MapEntry(:key, :value) in labels.entries) {
                  if (value == label) onChainSelected(key);
                }
              },
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            sliver: SliverList.list(children: children),
          ),
        ],
        bottomChild: switch (onAdvanced) {
          final action? => Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: BullSpacing.page,
              vertical: BullSpacing.xxs,
            ),
            child: BullAdvancedOptionsLink(
              label: copy.electrumAdvancedOptions,
              onPressed: action,
              bold: true,
            ),
          ),
          null => null,
        },
      ),
    );
  }
}

enum NetworkChain { bitcoin, liquid }

/// The server list a tile belongs to: Electrum and Mempool word the status,
/// the delete action and the default badge with their own translations.
enum NetworkServerFamily { electrum, mempool }

enum NetworkServerStatus { online, offline, checking, unknown }

typedef NetworkServerTileData = ({
  String host,
  NetworkServerFamily family,
  NetworkServerStatus status,
  bool encrypted,
  bool isDefault,
  bool showDragHandle,
  bool disabled,
  VoidCallback? onDelete,
});

class NetworkServerTile extends StatelessWidget {
  final NetworkServerTileData server;

  const NetworkServerTile({super.key, required this.server});

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    final electrum = server.family == NetworkServerFamily.electrum;
    return BullServerTile(
      title: server.host,
      statusColor: switch (server.status) {
        NetworkServerStatus.online => context.bull.success,
        NetworkServerStatus.offline => context.bull.warning,
        NetworkServerStatus.checking ||
        NetworkServerStatus.unknown => context.bull.textMuted,
      },
      statusLabel: switch (server.status) {
        NetworkServerStatus.online =>
          electrum ? copy.electrumServerOnline : copy.mempoolServerStatusOnline,
        NetworkServerStatus.offline =>
          electrum
              ? copy.electrumServerOffline
              : copy.mempoolServerStatusOffline,
        NetworkServerStatus.checking =>
          electrum ? copy.statusCheckUnknown : copy.mempoolServerStatusChecking,
        NetworkServerStatus.unknown =>
          electrum ? copy.statusCheckUnknown : copy.mempoolServerStatusUnknown,
      },
      badgeLabel: server.encrypted
          ? copy.serverEncrypted
          : copy.serverUnencrypted,
      originLabel: server.isDefault ? copy.networkServerDefault : null,
      badgeIsWarning: !server.encrypted,
      showDragHandle: server.showDragHandle,
      disabled: server.disabled,
      disabledLabel: copy.electrumServerNotUsed,
      onDelete: server.onDelete,
      deleteTooltip: server.onDelete == null
          ? null
          : electrum
          ? copy.electrumDelete
          : copy.mempoolServerDelete,
    );
  }
}

/// The Electrum servers of one chain (prototype `st-electrum` and
/// `st-electrum-custom`). Without a custom server the defaults are the ones
/// in use; with one, the custom servers lead and the defaults are listed as
/// unused.
class ElectrumServerListContent extends StatelessWidget {
  final List<Widget> defaults;
  final List<Widget> custom;
  final ReorderCallback onReorder;
  final Widget? error;

  const ElectrumServerListContent({
    super.key,
    required this.defaults,
    required this.custom,
    required this.onReorder,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error case final widget?) ...[const Gap(BullSpacing.md), widget],
        if (custom.isEmpty) ...[
          BullSectionHeader(title: copy.networkServersInUse),
          BullListGroup(children: defaults),
          _ServerListNote(copy.electrumServersIntro),
        ] else ...[
          BullSectionHeader(title: copy.electrumCustomServers),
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
          _ServerListNote(copy.electrumDragToReorder),
          BullSectionHeader(title: copy.electrumDefaultServers),
          BullListGroup(children: defaults),
          _ServerListNote(copy.electrumDefaultServersInfo),
        ],
        const Gap(BullSpacing.md),
      ],
    );
  }
}

/// The mempool server of one chain (prototype `st-mempool`): the default is
/// in use until a custom server replaces it.
class MempoolServerListContent extends StatelessWidget {
  final Widget? defaultServer;
  final Widget? customServer;

  const MempoolServerListContent({
    super.key,
    required this.defaultServer,
    required this.customServer,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (customServer case final server?) ...[
          BullSectionHeader(title: copy.mempoolSettingsCustomServer),
          server,
          BullSectionHeader(title: copy.mempoolSettingsDefaultServer),
          ?defaultServer,
        ] else ...[
          BullSectionHeader(title: copy.networkServersInUse),
          ?defaultServer,
        ],
        _ServerListNote(copy.mempoolCustomServerInfoDescription),
        const Gap(BullSpacing.md),
      ],
    );
  }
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
  final NetworkServerFamily family;
  final VoidCallback? onPressed;
  final bool? enabled;

  const NetworkAddServerButton({
    super.key,
    required this.family,
    required this.onPressed,
    this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    final label = switch (family) {
      NetworkServerFamily.electrum => copy.electrumAddCustomServer,
      NetworkServerFamily.mempool => copy.mempoolCustomServerAdd,
    };
    return Semantics(
      label: label,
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
