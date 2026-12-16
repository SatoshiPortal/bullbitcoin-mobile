import 'package:bull_logger/bull_logger.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';

/// Applies one staged custom server; false keeps it pending for the next
/// launch. The implementation probes the server and writes it to the owning
/// store, and is injected by the shell so this feature never depends on the
/// network feature.
typedef WizardServerApplier = Future<bool> Function(
  String url, {
  required bool enableSsl,
});

/// Applies the network privacy options staged before the app existed.
///
/// The shell probes custom Electrum and Mempool servers after startup so they cannot hold the app on its loading screen.
///
/// A field whose application fails stays pending and is retried on the next
/// launch, exactly like a failed settings write.
final class ApplyPendingNetworkPrivacyUsecase {
  final WizardRepository _wizardRepository;
  final WizardServerApplier _applyElectrumServer;
  final WizardServerApplier _applyMempoolServer;

  const ApplyPendingNetworkPrivacyUsecase({
    required this._wizardRepository,
    required this._applyElectrumServer,
    required this._applyMempoolServer,
  });

  /// Fields this use case owns; the wizard's other pending choices never
  /// travel through it.
  static const fields = <WizardField>{
    WizardField.electrumServer,
    WizardField.mempoolServer,
  };

  /// Returns the fields still pending, empty when everything was applied.
  Future<Set<WizardField>> execute({bool skipOnion = false}) async {
    final choices = await _wizardRepository.readPending();
    if (choices == null) return const {};
    if (choices.touched.intersection(fields).isEmpty) return const {};
    final failed = <WizardField>{};
    final deferred = <WizardField>{};
    Future<void> attempt(
      WizardField field,
      WizardServerChoice server,
      Future<bool> Function() apply,
    ) async {
      if (skipOnion && server.isOnion) {
        deferred.add(field);
        return;
      }
      var applied = false;
      try {
        applied = await apply();
      } on Exception {
        // The capability logs its own bounded reason; what matters here is
        // that the staged value is retained and retried.
        applied = false;
      }
      if (!applied) failed.add(field);
    }

    if (choices.touched.contains(WizardField.electrumServer)) {
      if (choices.electrumServer case final server?) {
        await attempt(
          WizardField.electrumServer,
          server,
          () => _applyElectrumServer(server.url, enableSsl: server.enableSsl),
        );
      }
    }
    if (choices.touched.contains(WizardField.mempoolServer)) {
      if (choices.mempoolServer case final server?) {
        await attempt(
          WizardField.mempoolServer,
          server,
          () => _applyMempoolServer(server.url, enableSsl: server.enableSsl),
        );
      }
    }

    await _settle(choices, failed, deferred);
    return failed;
  }

  /// Saves what still needs a retry, and only that: the wizard's other
  /// pending choices, written by the startup flush, must survive here.
  ///
  /// Saving replaces the staged blob, so the fields this pass applied are
  /// dropped by the repository even though their values are still carried
  /// here. A field that failed stays staged and is retried on the next
  /// launch.
  Future<void> _settle(
    WizardChoices choices,
    Set<WizardField> failed,
    Set<WizardField> deferred,
  ) async {
    final remaining = choices.touched
        .difference(fields)
        .union(failed)
        .union(deferred);
    if (remaining.isEmpty) {
      await _wizardRepository.clearPending();
      return;
    }
    if (failed.isNotEmpty) {
      log.warning(
        'Network privacy choices could not be applied: '
        '${failed.map((field) => field.name).join(', ')}',
      );
    }
    await _wizardRepository.savePending(
      WizardChoices(
        screenPrivacy: choices.screenPrivacy,
        network: choices.network,
        language: choices.language,
        themeMode: choices.themeMode,
        defaultCurrency: choices.defaultCurrency,
        reportingConsent: choices.reportingConsent,
        exchangeAccess: choices.exchangeAccess,
        backgroundTasks: choices.backgroundTasks,
        electrumServer: choices.electrumServer,
        mempoolServer: choices.mempoolServer,
        dataBackup: choices.dataBackup,
        touched: remaining,
      ),
    );
  }
}
