import 'dart:ui' show PlatformDispatcher;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:legacy_storage/coordination.dart'
    show StorageCutoverFailureStage;
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart' show Language;

import '../../../generated/l10n/startup_localizations.dart';
import '../../setup_progress.dart';

BullAppSetupScene startupScene(
  StartupProgressController controller,
  StartupLocalizations loc,
) => BullAppSetupScene(
  owners: [
    for (final entry in controller.owners.entries)
      BullSetupOwner(
        id: entry.key,
        label: _ownerLabel(loc, entry.key),
        state: switch (entry.value) {
          StartupOwnerState.pending => BullSetupOwnerState.pending,
          StartupOwnerState.inFlight => BullSetupOwnerState.inFlight,
          StartupOwnerState.initialized ||
          StartupOwnerState.imported ||
          StartupOwnerState.skipped => BullSetupOwnerState.admitted,
          StartupOwnerState.failed => BullSetupOwnerState.failed,
        },
      ),
  ],
  phases: [
    BullSetupPhase(
      label: loc.setupInventory,
      state: controller.inventoryFailure
          ? BullSetupPhaseState.failed
          : controller.inventoryOpen
          ? BullSetupPhaseState.done
          : controller.storageAdmitted
          ? BullSetupPhaseState.active
          : BullSetupPhaseState.pending,
      indeterminate: false,
    ),
    BullSetupPhase(
      label: loc.setupFinalizing,
      state: controller.inventoryOpen
          ? BullSetupPhaseState.active
          : BullSetupPhaseState.pending,
      indeterminate: controller.inventoryOpen,
    ),
  ],
  failure: controller.globalFault
      ? controller.failureStage == StorageCutoverFailureStage.finalAdmission
            ? BullSetupArchFailure.crown
            : BullSetupArchFailure.centre
      : null,
);

String _ownerLabel(StartupLocalizations loc, String id) => switch (id) {
  'announcements' => loc.setupOwnerAnnouncements,
  'order_swaps' => loc.setupOwnerOrders,
  'swaps' => loc.setupOwnerSwaps,
  'payjoin' => loc.setupOwnerPayjoin,
  'recoverbull' => loc.setupOwnerRecoverbull,
  'secrets' => loc.setupOwnerSecrets,
  'signers' => loc.setupOwnerSigners,
  'preferences' => loc.setupOwnerPreferences,
  'mempool' => loc.setupOwnerMempool,
  'electrum' => loc.setupOwnerElectrum,
  'labels' => loc.setupOwnerLabels,
  'exchange' => loc.setupOwnerExchange,
  _ => loc.setupOwnerOther,
};

final class StartupProgressScreen extends StatelessWidget {
  final StartupProgressController controller;

  const StartupProgressScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final platform = PlatformDispatcher.instance.locale;
    final language = Language.fromLocaleTags(
      languageCode: platform.languageCode,
      countryCode: platform.countryCode,
      scriptCode: platform.scriptCode,
    );
    final locale = Locale.fromSubtags(
      languageCode: language.languageCode,
      scriptCode: language.scriptCode,
      countryCode: language.countryCode,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(AppThemeType.dark),
      locale: locale,
      localizationsDelegates: [
        StartupLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: StartupLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          final loc = StartupLocalizations.of(context);
          return ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final scene = startupScene(controller, loc);
              final steps = [
                loc.setupMigration,
                loc.setupStorage,
                ...scene.phases.map((p) => p.label),
              ];
              final completed = controller.inventoryOpen
                  ? 3
                  : controller.storageAdmitted
                  ? 2
                  : controller.migrationDone
                  ? 1
                  : 0;
              final failureIndex = scene.fault
                  ? controller.inventoryFailure ||
                            controller.failureStage ==
                                StorageCutoverFailureStage.finalAdmission
                        ? 2
                        : completed
                  : null;
              return BullPaymentTransition(
                network: BullPaymentNetwork.appSetup,
                phase: controller.success
                    ? BullPaymentPhase.success
                    : scene.fault
                    ? BullPaymentPhase.failed
                    : BullPaymentPhase.sending,
                progress: BullPaymentProgress(
                  steps: steps,
                  completed: completed,
                  failedAt: failureIndex,
                  setup: scene,
                ),
                status: controller.success
                    ? loc.setupReady
                    : scene.fault
                    ? switch (failureIndex) {
                        0 => loc.setupMigrationPaused,
                        1 => loc.setupStoragePaused,
                        _ => loc.setupInventoryPaused,
                      }
                    : switch (completed) {
                        0 => loc.setupPreparingMigration,
                        1 => loc.setupPreparing,
                        2 => loc.setupInventory,
                        _ => loc.setupFinalizing,
                      },
                onDone: () => controller.animationDone(
                  reducedMotion:
                      MediaQuery.disableAnimationsOf(context) ||
                      MediaQuery.reduceMotionOf(context),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
