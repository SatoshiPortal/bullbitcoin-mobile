import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_backend_form_state.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';

/// The Blindbit and Electrum servers of a backend form as read rows, each with
/// its connection test's result. The full failure text stays in the sheet.
class SpServerSummary<S extends SpBackendFormState<S>> extends StatelessWidget {
  const SpServerSummary({super.key, required this.state, required this.onTap});

  final S state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final loc = context.silentLoc;
    SpServerRowData row(String label, String url, SpConnectionStatus status) {
      final (display, statusLabel) = switch (status) {
        SpConnectionStatus.untested => (SpBackendTestDisplay.untested, ''),
        SpConnectionStatus.testing => (
          SpBackendTestDisplay.testing,
          loc.silentTestingConnection,
        ),
        SpConnectionStatus.ok => (
          SpBackendTestDisplay.connected,
          loc.silentConnected,
        ),
        SpConnectionStatus.failed => (
          SpBackendTestDisplay.failed,
          loc.silentConnectionFailed,
        ),
      };
      return (
        label: label,
        url: url,
        status: display,
        statusLabel: statusLabel,
      );
    }

    return SpServerRows(
      editLabel: loc.silentSettingsBackendConfig,
      onTap: onTap,
      servers: [
        row(
          loc.silentBlindbitUrlLabel,
          state.blindbitUrl,
          state.blindbitStatus,
        ),
        row(
          loc.silentElectrumUrlLabel,
          state.electrumUrl,
          state.electrumStatus,
        ),
      ],
    );
  }
}

/// Resolves feature-owned backend connection state for the shared form.
class SpBackendConfigForm<S extends SpBackendFormState<S>>
    extends StatelessWidget {
  const SpBackendConfigForm({
    super.key,
    required this.networkField,
    required this.state,
    required this.isBusy,
    required this.onFetchDefaults,
    required this.onBlindbitChanged,
    required this.onTestBlindbit,
    required this.onElectrumChanged,
    required this.onTestElectrum,
    this.extraFields,
    required this.submit,
  });

  final Widget networkField;
  final S state;
  final bool isBusy;
  final VoidCallback onFetchDefaults;
  final ValueChanged<String> onBlindbitChanged;
  final VoidCallback onTestBlindbit;
  final ValueChanged<String> onElectrumChanged;
  final VoidCallback onTestElectrum;
  final Widget? extraFields;
  final Widget submit;

  @override
  Widget build(BuildContext context) {
    final loc = context.silentLoc;
    return SpBackendFormSection(
      networkField: networkField,
      extraFields: extraFields,
      isBusy: isBusy,
      submit: submit,
      error: state.error?.toTranslated(context),
      fetchDefaultsLabel: state.network == BitcoinNetwork.regtest
          ? loc.silentFetchRegtestDefaults
          : null,
      onFetchDefaults: state.isFetchingDefaults || isBusy
          ? null
          : onFetchDefaults,
      testLabel: loc.silentTestButton,
      blindbit: _field(
        context,
        loc.silentBlindbitUrlLabel,
        state.blindbitUrl,
        state.blindbitStatus,
        state.blindbitStatusError,
        onBlindbitChanged,
        onTestBlindbit,
      ),
      electrum: _field(
        context,
        loc.silentElectrumUrlLabel,
        state.electrumUrl,
        state.electrumStatus,
        state.electrumStatusError,
        onElectrumChanged,
        onTestElectrum,
      ),
    );
  }

  SpBackendFieldData _field(
    BuildContext context,
    String label,
    String value,
    SpConnectionStatus status,
    SilentFailure? error,
    ValueChanged<String> onChanged,
    VoidCallback onTest,
  ) {
    final loc = context.silentLoc;
    final (display, statusLabel) = switch (status) {
      SpConnectionStatus.untested => (SpBackendTestDisplay.untested, ''),
      SpConnectionStatus.testing => (
        SpBackendTestDisplay.testing,
        loc.silentTestingConnection,
      ),
      SpConnectionStatus.ok => (
        SpBackendTestDisplay.connected,
        loc.silentConnected,
      ),
      SpConnectionStatus.failed => (
        SpBackendTestDisplay.failed,
        error?.toTranslated(context) ?? loc.silentConnectionFailed,
      ),
    };
    return (
      label: label,
      value: value,
      status: display,
      statusLabel: statusLabel,
      onChanged: onChanged,
      onTest: onTest,
    );
  }
}
