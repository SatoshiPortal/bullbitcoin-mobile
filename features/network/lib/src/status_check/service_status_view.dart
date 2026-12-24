import 'dart:async';

import 'domain/service_status.dart';
import '../network_l10n.dart';
import 'domain/network_failure.dart';
import 'presentation/network_failure_l10n.dart';
import 'status_session.dart';

import 'package:bull_ui/bull_ui.dart'
    show BullRefreshIndicatorState, SettingsListRow;
import 'package:network_pages/network_pages.dart'
    show
        NetworkSettingsPage,
        ServiceIndicator,
        ServiceStatusBody,
        ServiceStatusItemData;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Err, Ok, Result;

class ServiceStatusView extends StatefulWidget {
  final NetworkStatus status;
  final ({String label, VoidCallback onOpen}) Function(BuildContext)? logs;

  const ServiceStatusView({required this.status, this.logs, super.key});

  @override
  State<ServiceStatusView> createState() => _ServiceStatusViewState();
}

class _ServiceStatusViewState extends State<ServiceStatusView> {
  final _refreshIndicatorKey = GlobalKey<BullRefreshIndicatorState>();
  late final StatusSession _session;
  late final Stream<Result<StatusSnapshot, NetworkFailure>> _updates;

  @override
  void initState() {
    super.initState();
    _session = widget.status.session();
    _updates = _session.watch();
    // Show refresh feedback while the first check runs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshIndicatorKey.currentState?.requestRefresh();
    });
  }

  @override
  void dispose() {
    unawaited(_session.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logs = widget.logs?.call(context);
    return NetworkSettingsPage(
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      title: context.loc.statusCheckTitle,
      body: StreamBuilder<Result<StatusSnapshot, NetworkFailure>>(
        stream: _updates,
        builder: (context, update) {
          final serviceStatus = switch (update.data) {
            Ok(:final value) => value.services,
            _ => _session.snapshot.services,
          };
          final failure = switch (update.data) {
            Err(:final failure) => failure,
            _ => null,
          };

          final loc = context.loc;
          ServiceStatusItemData item(ServiceStatusInfo service, String label) =>
              (
                label: label,
                status: switch (service.status) {
                  ServiceStatus.online => loc.statusCheckOnline,
                  ServiceStatus.offline => loc.statusCheckOffline,
                  ServiceStatus.unknown => loc.statusCheckUnknown,
                  ServiceStatus.disabled => loc.statusCheckDisabled,
                },
                indicator: switch (service.status) {
                  ServiceStatus.online => ServiceIndicator.online,
                  ServiceStatus.offline => ServiceIndicator.offline,
                  ServiceStatus.unknown ||
                  ServiceStatus.disabled => ServiceIndicator.muted,
                },
              );

          final lastChecked = serviceStatus.lastChecked;
          return ServiceStatusBody(
            indicatorKey: _refreshIndicatorKey,
            onRefresh: () async {
              final _ = await _session.check();
            },
            error: failure?.toTranslated(context),
            items: [
              item(
                serviceStatus.internetConnection,
                loc.statusCheckInternetConnection,
              ),
              item(
                serviceStatus.bitcoinElectrum,
                loc.statusCheckBitcoinElectrum,
              ),
              item(serviceStatus.liquidElectrum, loc.statusCheckLiquidElectrum),
              item(serviceStatus.payjoin, loc.statusCheckPayjoin),
              item(serviceStatus.pricer, loc.statusCheckPricer),
              item(serviceStatus.mempool, loc.statusCheckMempool),
              if (serviceStatus.silent case final silent?)
                item(silent, loc.statusCheckSilentPayments),
              item(serviceStatus.tor, loc.statusCheckTor),
              item(serviceStatus.recoverbull, loc.statusCheckRecoverBull),
            ],
            lastChecked: lastChecked == null
                ? null
                : loc.statusCheckLastChecked(_formatDateTime(lastChecked)),
            outdatedMessage: failure != null && lastChecked != null
                ? loc.statusCheckResultsMayBeOutdated
                : null,
            footer: logs == null
                ? null
                : SettingsListRow(
                    title: logs.label,
                    icon: Icons.article_outlined,
                    onTap: logs.onOpen,
                  ),
          );
        },
      ),
    );
  }
}

String _formatDateTime(DateTime dateTime) {
  return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
}
