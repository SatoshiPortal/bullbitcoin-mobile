import 'package:primitives/primitives.dart' show Err, Ok;

import 'dart:async';
import 'dart:io';

import 'package:bb_mobile/app.dart';
import 'package:legacy_rescue/legacy_rescue.dart' show LegacyRescueFeature;
import 'package:startup/startup.dart'
    show
        AppInitErrorView,
        InventoryRecoveryRequired,
        InventoryUnreadableView,
        StartupProgressController;
import 'package:settings/settings.dart';
import 'package:bb_mobile/init.dart';
import 'package:notifications/payment_store.dart' show PaymentNotifications;
import 'package:bb_mobile/generated/flutter_gen/assets.gen.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_ui/bull_ui.dart' show BullSupportScope;
import 'package:exchange/exchange.dart'
    show ExchangeAvailability, ExchangePlatform;
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, visibleForTesting;
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:legacy_storage/legacy_storage.dart' show LegacyImportFailure;
import 'package:material_ui/material_ui.dart';
import 'package:send/setup.dart' show SendPaymentLinks;
import 'package:wizard/wizard.dart';
import 'package:path_provider/path_provider.dart';
import 'package:bb_mobile/locator.dart' show locator;

/// The classification of the previous install's storage. Production
/// asks [LegacyRescueFeature], which owns the probe and the fail-closed
/// decision; the focused test scripts the answer, exactly as the background
/// admission does.
typedef LegacyRescueAdmission = Future<Widget?> Function();

Future<void> startApp() {
  SendPaymentLinks? captured;
  return startAppWith(
    admit: admitLegacyRescue,
    prepare: () async {
      final links = SendPaymentLinks.capture();
      var prepared = false;
      try {
        prepared = await _prepareStartup();
        if (prepared) captured = links;
        return prepared;
      } finally {
        if (!prepared) await links.close();
      }
    },
    launch: () => _launchApp(captured),
  );
}

/// Starts the app through the two steps the terminal rescue can short-circuit.
///
/// [admit] answers whether the rescue already took over startup. When it did,
/// the wizard, `Bull.init`, the app and its background work must not run: the
/// rescue screen is the only destination of a device holding a previous
/// install's seeds. The steps are seams so the focused test can prove that
/// ordering without a device.
@visibleForTesting
Future<void> startAppWith({
  required Future<bool> Function() admit,
  required Future<bool> Function() prepare,
  required void Function() launch,
}) async {
  await runZonedGuarded(
    () async {
      try {
        WidgetsFlutterBinding.ensureInitialized();
        // Before any wizard, storage path or `Bull.init`: an Android device
        // that still holds a previous install's seeds belongs to the rescue
        // alone, and a store this build cannot read must never fall through to
        // the ordinary startup.
        if (await admit()) return;
        if (!await prepare()) return;
      } catch (error, stackTrace) {
        log.severe(message: 'App Init Error', error: error, trace: stackTrace);
        _showInitError(error);
        return;
      } finally {
        // Make sure the just-logged severe line is on disk before we
        // render AppInitErrorView — the user typically shares logs
        // from that screen to support, and the buffered severe write
        // would otherwise still be pending in the IOSink.
        await log.flush();
      }
      launch();
    },
    (error, stackTrace) {
      // Use try-catch to prevent cascading crashes if logging itself fails
      try {
        log.severe(
          message: 'Global Unhandled Error',
          error: error,
          trace: stackTrace,
        );
      } catch (_) {
        debugPrint(
          'Global Unhandled Error (logger failed): $error\n$stackTrace',
        );
      } finally {
        // Best-effort: push the just-queued severe write to disk before
        // a potential subsequent crash takes the isolate down. The
        // handler signature is synchronous so we can't await here;
        // `_queueWrite` is itself `unawaited` for SEVERE flushes which
        // means this scheduled flush is still racy at process death.
        // Sentry preserves the event independently via `Report.error`.
        unawaited(log.flush());
      }
    },
  );
}

/// Admits the terminal legacy rescue in place of the ordinary startup.
///
/// Returns `true` when the rescue screen has been shown and startup must stop.
/// The decision itself — the platform check, the read-only inspection and the
/// fail-closed reading of it — belongs to [LegacyRescueFeature], which owns the
/// policy; this shell only composes what the rescue needs before the ordinary
/// startup exists: its best-effort support log and the app mount.
///
/// Nothing else is opened before the decision: the wizard, the app databases
/// and the reporter are all behind it.
@visibleForTesting
Future<bool> admitLegacyRescue({
  LegacyRescueAdmission? admit,
  Future<Directory> Function()? documentsDirectory,
  Future<void> Function(Directory documents)? initializeSupportLogging,
  void Function(Widget app)? launch,
}) async {
  final rescue = await (admit ?? _admitLegacyRescue)();
  if (rescue == null) return false;

  // The rescue itself needs no path: the native reader resolves the previous
  // install's storage, so a directory that cannot be resolved never withholds
  // the only screen this cohort can reach. Only the support log needs one, and
  // it is best effort.
  try {
    final documents =
        await (documentsDirectory ?? getApplicationDocumentsDirectory)();
    try {
      await (initializeSupportLogging ?? _initializeLegacyRescueLogs)(
        documents,
      );
    } on Exception {
      debugPrint('Legacy rescue logging unavailable');
    }
  } on Exception {
    debugPrint('Legacy rescue documents unavailable');
  }

  (launch ?? runApp)(rescue);
  return true;
}

/// The rescue's own support logs, deliberately without the reporter: this
/// cohort never answered this build's consent wizard, so no automatic event
/// may leave the device.
Future<void> _initializeLegacyRescueLogs(Directory documents) =>
    initializeLogging(directory: documents);

/// Asks the feature whether this device must be rescued, with the app's own
/// support action and the localization delegates the pre-router mount needs.
Future<Widget?> _admitLegacyRescue() => LegacyRescueFeature.admit(
  onContactSupport: Support.contactSupport,
  present: runApp,
  extraLocalizations: const [SettingsLocalizations.delegate],
);

/// The ordinary startup: the pre-init wizard, then `Bull.init`.
///
/// Returns `false` when startup must stop on the init error screen.
Future<bool> _prepareStartup() async {
  final wizard = WizardFeature.mount();
  var allowDeveloperNetwork = false;
  try {
    allowDeveloperNetwork = await WizardFeature.mayOfferInitialNetwork(
      documents: await getApplicationDocumentsDirectory(),
      support: await getApplicationSupportDirectory(),
    );
  } on Exception {
    // Unavailable evidence must not unlock first-install controls.
  }
  final startup = await wizard.runIfNeeded(
    allowDeveloperNetwork: allowDeveloperNetwork,
    notificationChannelId: PaymentNotifications.channelId,
    branding: WizardBranding(
      headerLogo: AssetImage(Assets.logos.bbLogoSmall.path),
      welcomeLogo: AssetImage(Assets.logos.bbLogoWhite.path),
      welcomePattern: AssetImage(Assets.backgrounds.bgLong.path),
    ),
    exchangeAllowed: ExchangeAvailability.platformAllowed(
      defaultTargetPlatform == TargetPlatform.iOS
          ? ExchangePlatform.ios
          : ExchangePlatform.other,
    ),
  );
  if (startup case Err(:final failure)) {
    _showInitError(failure);
    return false;
  }
  final controller = StartupProgressController();
  try {
    if (startup case Ok(value: WizardRun.completed)) {
      controller.showPreparing();
    }
    if (await Bull.init(
          retryStorage: _retryStorage,
          blockedInventory: _blockedInventory,
          progress: controller,
          wizard: wizard,
        )
        case Err(:final failure)) {
      log.severe(
        message: 'App Init Error',
        error: failure,
        trace: StackTrace.current,
      );
      _showInitError(failure);
      return false;
    }
    await controller.finish();
  } finally {
    controller.close();
  }
  return true;
}

/// Shows the app and attaches the work that follows a completed startup.
void _launchApp(SendPaymentLinks? links) {
  if (links != null) {
    locator.registerSingleton(links, dispose: (links) => links.close());
  }
  runApp(const BullBitcoinWalletApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(Bull.startBackgroundWork());
  });
  _refreshDiagnosticContextAfterFirstFrame();
}

Future<void> _retryStorage(LegacyImportFailure failure) async {
  final retry = Completer<void>();
  log.warning('Application storage preparation could not complete');
  _showInitError(failure, onRetry: retry.complete);
  await log.flush();
  await retry.future;
}

/// Blocks on an unreadable wallet storage until the user asks to retry. The
/// screen has no action that changes the stored data.
Future<void> _blockedInventory(InventoryRecoveryRequired failure) async {
  final retry = Completer<void>();
  log.severe(
    message: 'Wallet storage unreadable',
    error: failure,
    trace: StackTrace.current,
  );
  runApp(
    BullSupportScope(
      onContactSupport: Support.contactSupport,
      child: InventoryUnreadableView(
        onRetry: retry.complete,
        onQuit: () => unawaited(SystemNavigator.pop()),
        extraLocalizations: const [SettingsLocalizations.delegate],
      ),
    ),
  );
  _refreshDiagnosticContextAfterFirstFrame();
  await log.flush();
  await retry.future;
}

void _showInitError(Object error, {VoidCallback? onRetry}) {
  runApp(
    BullSupportScope(
      onContactSupport: Support.contactSupport,
      child: AppInitErrorView(
        error: error,
        onRetry: onRetry,
        onMachineTranslationSelected: TranslationWarningBottomSheet.show,
        extraLocalizations: const [SettingsLocalizations.delegate],
      ),
    ),
  );
  _refreshDiagnosticContextAfterFirstFrame();
}

void _refreshDiagnosticContextAfterFirstFrame() {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(log.refreshDiagnosticContext());
  });
}
