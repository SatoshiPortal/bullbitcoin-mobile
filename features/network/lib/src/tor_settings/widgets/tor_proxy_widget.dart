import 'dart:async';

import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' show Builder;

import '../presentation/tor_settings_cubit.dart';
import 'tor_connection_status_card.dart';
import 'tor_proxy_bottom_sheet.dart';

final class TorProxyWidget extends StatelessWidget {
  const TorProxyWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<TorSettingsCubit>();
    final state = cubit.state;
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
    final externalRoute = switch ((attemptedPort, state.connection)) {
      (final port?, TorReady(:final route))
          when route.source == TorSource.external =>
        TorStatusAttemptedRoute(attempted: port, active: route.endpoint.port),
      (final port?, _) => TorStatusKeptRoute(
        attempted: port,
        kept: state.torProxyPort,
      ),
      (null, _) => TorStatusOrbotRoute(state.torProxyPort),
    };
    final embeddedRoute = switch (activeTransport) {
      TorTransport.direct => const TorStatusEmbeddedRoute(
        TorTransportChoice.direct,
      ),
      TorTransport.snowflake => const TorStatusEmbeddedRoute(
        TorTransportChoice.snowflake,
      ),
      null => null,
    };
    final attempt = switch ((external, attemptedPort)) {
      (false, final port?) when failedAttempt => (
        state: TorProxyAttemptState.unavailable,
        port: port,
      ),
      (false, final port?) when checkingAttempt => (
        state: TorProxyAttemptState.checking,
        port: port,
      ),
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
      status: TorConnectionStatusCard(
        connection: connection,
        external: external,
        mode: state.transportMode,
        route: external ? externalRoute : embeddedRoute,
        proxyAttempt: attempt,
        proxyAttemptChecking: !external && checkingAttempt,
        onConnect: external ? null : () => unawaited(cubit.startEmbeddedTor()),
        onRetry: external
            ? retryProxy
            : () => unawaited(cubit.startEmbeddedTor()),
        onRetryOrbot: !external && failedAttempt ? retryProxy : null,
      ),
      external: external,
      port: state.torProxyPort,
      mode: _choice(state.transportMode),
      onEditProxy: () => _editProxy(context, cubit),
      onPickTransport: () => _pickTransport(context, cubit),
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
    final result = await showTorSettingsSheet<TorTransportChoice>(
      context,
      Builder(
        builder: (sheetContext) => TorTransportSheet(
          selected: _choice(mode),
          onSelected: (value) => Navigator.pop(sheetContext, value),
          onClose: () => Navigator.pop(sheetContext),
        ),
      ),
    );
    if (context.mounted && result != null && !cubit.state.useTorProxy) {
      await cubit.updateTransportMode(_mode(result));
    }
  }

  TorTransportChoice _choice(TorTransportMode mode) => switch (mode) {
    TorTransportMode.automatic => TorTransportChoice.automatic,
    TorTransportMode.direct => TorTransportChoice.direct,
    TorTransportMode.snowflake => TorTransportChoice.snowflake,
  };

  TorTransportMode _mode(TorTransportChoice choice) => switch (choice) {
    TorTransportChoice.automatic => TorTransportMode.automatic,
    TorTransportChoice.direct => TorTransportMode.direct,
    TorTransportChoice.snowflake => TorTransportMode.snowflake,
  };
}
