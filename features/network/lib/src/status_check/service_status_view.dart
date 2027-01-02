import 'dart:async';

import 'package:bull_ui/bull_ui.dart' show BullRefreshIndicatorState;
import 'package:material_ui/material_ui.dart';
import 'package:network_pages/network_pages.dart';
import 'package:primitives/primitives.dart' show Err, Ok, Result;

import 'domain/network_failure.dart';
import 'domain/service_status.dart';
import 'presentation/network_failure_l10n.dart';
import 'status_session.dart';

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
    return StreamBuilder<Result<StatusSnapshot, NetworkFailure>>(
      stream: _updates,
      builder: (context, update) {
        final services = switch (update.data) {
          Ok(:final value) => value.services,
          _ => _session.snapshot.services,
        };
        final failure = switch (update.data) {
          Err(:final failure) => failure,
          _ => null,
        };
        ServiceAvailability availability(ServiceStatusInfo service) =>
            switch (service.status) {
              ServiceStatus.online => ServiceAvailability.online,
              ServiceStatus.offline => ServiceAvailability.offline,
              ServiceStatus.unknown => ServiceAvailability.unknown,
              ServiceStatus.disabled => ServiceAvailability.disabled,
              ServiceStatus.loginRefused => ServiceAvailability.loginRefused,
            };
        final lastChecked = services.lastChecked;
        return ServiceStatusPage(
          onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
              ? () => Navigator.maybePop(context)
              : null,
          onOpenLogs: logs?.onOpen,
          logsLabel: logs?.label,
          indicatorKey: _refreshIndicatorKey,
          onRefresh: () async {
            final _ = await _session.check();
          },
          error: failure?.toTranslated(context),
          checkedTime: lastChecked == null
              ? null
              : _formatDateTime(lastChecked),
          services: {
            ServiceStatusKind.internet: availability(
              services.internetConnection,
            ),
            ServiceStatusKind.bitcoin: availability(services.bitcoinElectrum),
            ServiceStatusKind.liquid: availability(services.liquidElectrum),
            ServiceStatusKind.payjoin: availability(services.payjoin),
            ServiceStatusKind.prices: availability(services.pricer),
            ServiceStatusKind.mempool: availability(services.mempool),
            if (services.silent case final silent?)
              ServiceStatusKind.silentPayments: availability(silent),
            ServiceStatusKind.tor: availability(services.tor),
            ServiceStatusKind.recoverBull: availability(services.recoverbull),
          },
        );
      },
    );
  }
}

String _formatDateTime(DateTime dateTime) {
  return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
}
