import 'dart:async';

import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart'
    show TorSettingsContent, TorTransportSheet, showTorSettingsSheet;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' show Builder;

import '../../network_l10n.dart';
import '../presentation/tor_settings_cubit.dart';
import 'tor_connection_status_card.dart';
import 'tor_proxy_bottom_sheet.dart';

final class TorProxyWidget extends StatelessWidget {
  const TorProxyWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<TorSettingsCubit>();
    final state = cubit.state;
    final loc = context.loc;
    final external = state.useTorProxy;
    final connection = external
        ? state.externalProxyAttempt ?? state.connection
        : state.embeddedConnection;
    final attemptedPort = state.externalProxyAttemptPort;
    final failedAttempt = state.externalProxyAttempt is TorUnavailable;
    final checkingAttempt = state.externalProxyAttempt is TorConnecting;
    final activeTransport = switch (state.embeddedConnection) {
      TorReady(:final route) => route.transport,
      TorConnecting(:final transport) => transport,
      _ => null,
    };
    final externalPortLabel = switch ((attemptedPort, state.connection)) {
      (final port?, TorReady(:final route))
          when route.source == TorSource.external =>
        loc.torSettingsProxyAttemptWithActivePort(port, route.endpoint.port),
      (final port?, _) =>
        '${loc.torSettingsProxyAttemptPort(port)} · ${loc.torSettingsProxyKeptPort(state.torProxyPort)}',
      (null, _) => 'Orbot · ${loc.torSettingsPortDisplay(state.torProxyPort)}',
    };
    final embeddedRouteLabel = switch (activeTransport) {
      TorTransport.direct => loc.torSettingsActiveTransport(
        loc.torSettingsModeDirect,
      ),
      TorTransport.snowflake => loc.torSettingsActiveTransport(
        loc.torSettingsModeSnowflake,
      ),
      null => null,
    };
    final attemptLabel = switch ((external, attemptedPort)) {
      (false, final port?) when failedAttempt =>
        '${loc.torSettingsExternalProxyUnavailable} · ${loc.torSettingsProxyAttemptPort(port)}',
      (false, final port?) when checkingAttempt =>
        '${loc.torSettingsExternalProxyChecking} · ${loc.torSettingsProxyAttemptPort(port)}',
      _ => null,
    };

    void retryProxy() {
      if (attemptedPort != null) {
        unawaited(
          cubit.updateTorSettings(
            useTorProxy: true,
            torProxyPort: attemptedPort,
          ),
        );
      } else {
        unawaited(cubit.checkConnectionStatus());
      }
    }

    return TorSettingsContent(
      connectionTitle: loc.torSettingsConnectionStatus,
      status: TorConnectionStatusCard(
        connection: connection,
        external: external,
        mode: state.transportMode,
        routeLabel: external ? externalPortLabel : embeddedRouteLabel,
        proxyAttemptLabel: attemptLabel,
        proxyAttemptChecking: !external && checkingAttempt,
        onConnect: external ? null : () => unawaited(cubit.startEmbeddedTor()),
        onRetry: external
            ? retryProxy
            : () => unawaited(cubit.startEmbeddedTor()),
        onRetryOrbot: !external && failedAttempt ? retryProxy : null,
      ),
      settingsTitle: loc.torSettingsOptions,
      proxy: (
        title: loc.torSettingsExternalProxyTitle,
        subtitle:
            '${external ? loc.torSettingsProxySelected : loc.torSettingsProxyNotSelected} · ${loc.torSettingsPortDisplay(state.torProxyPort)}',
        onTap: () => _editProxy(context, cubit),
      ),
      advanced: external
          ? null
          : (
              title: loc.torSettingsTransportMode,
              subtitle: _modeLabel(context, state.transportMode),
              onTap: () => _pickTransport(context, cubit),
            ),
      routingNote: loc.torSettingsEmbeddedDescription,
    );
  }

  Future<void> _editProxy(BuildContext context, TorSettingsCubit cubit) async {
    final state = cubit.state;
    final failedAttempt = state.externalProxyAttempt is TorUnavailable;
    final draftPort = failedAttempt ? state.externalProxyAttemptPort : null;
    final result = await TorProxyBottomSheet.show(
      context,
      external: state.useTorProxy || failedAttempt,
      port: draftPort ?? state.torProxyPort,
    );
    if (!context.mounted) return;
    if (result case (final external, final port)) {
      await cubit.updateTorSettings(useTorProxy: external, torProxyPort: port);
    }
  }

  Future<void> _pickTransport(
    BuildContext context,
    TorSettingsCubit cubit,
  ) async {
    final mode = cubit.state.transportMode;
    final result = await showTorSettingsSheet<TorTransportMode>(
      context,
      Builder(
        builder: (sheetContext) => TorTransportSheet(
          title: context.loc.torSettingsTransportMode,
          options: TorTransportMode.values,
          selected: mode,
          label: (value) => value == TorTransportMode.automatic
              ? context.loc.torSettingsModeRecommended
              : _modeLabel(context, value),
          description: (value) => _modeDescription(context, value),
          onSelected: (value) => Navigator.pop(sheetContext, value),
          onClose: () => Navigator.pop(sheetContext),
        ),
      ),
    );
    if (context.mounted && result != null && !cubit.state.useTorProxy) {
      await cubit.updateTransportMode(result);
    }
  }

  String _modeLabel(BuildContext context, TorTransportMode mode) =>
      switch (mode) {
        TorTransportMode.automatic => context.loc.torSettingsModeAutomatic,
        TorTransportMode.direct => context.loc.torSettingsModeDirect,
        TorTransportMode.snowflake => context.loc.torSettingsModeSnowflake,
      };

  String _modeDescription(BuildContext context, TorTransportMode mode) =>
      switch (mode) {
        TorTransportMode.automatic =>
          context.loc.torSettingsModeAutomaticDescription,
        TorTransportMode.direct => context.loc.torSettingsModeDirectDescription,
        TorTransportMode.snowflake =>
          context.loc.torSettingsModeSnowflakeDescription,
      };
}
