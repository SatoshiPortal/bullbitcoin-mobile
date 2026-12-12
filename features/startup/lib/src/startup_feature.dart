import 'package:access/access.dart';
import 'package:bull_logger/bull_logger.dart';

import 'domain/app_startup_failure.dart';

import 'package:bull_logs/bull_logs.dart' show LogsFacade;
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_tor/tor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:preferences/preferences.dart';
import 'package:provisioning/provisioning.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart';
import 'package:swaps/swaps.dart';

import 'domain/usecases/check_for_existing_default_wallets_usecase.dart';
import 'domain/usecases/get_startup_pin_status_usecase.dart';
import 'domain/usecases/initialize_required_tor_usecase.dart';
import 'domain/usecases/prepare_wallet_startup_usecase.dart';
import 'domain/usecases/restore_missing_default_secret_usecase.dart';
import 'presentation/bloc/app_startup_bloc.dart';
import 'app_startup_widget.dart';

final class StartupFeature {
  final PrepareWalletStartupUsecase _prepareWalletStartup;
  final RestoreMissingDefaultSecretUsecase _restoreMissingDefaultSecret;
  Future<void>? _preparing;
  Result<WalletStartup, AppStartupFailure>? _prepared;

  StartupFeature._(
    this._prepareWalletStartup,
    this._restoreMissingDefaultSecret,
  );

  static StartupFeature mount({
    required Preferences preferences,
    required Secrets secrets,
    required SecretsInventory inventory,
    required DefaultWalletRepair repair,
    required MainnetBackupLookup backupLookup,
    required Tor tor,
    required SwapStartup swapStartup,
  }) => StartupFeature._(
    PrepareWalletStartupUsecase(
      const GetStartupPinStatusUsecase(Access()),
      CheckForExistingDefaultWalletsUsecase(
        preferences: preferences,
        inventory: inventory,
        hasWallets: inventory.hasWallets,
        secrets: secrets,
        repair: repair,
      ),
      swapStartup,
      InitializeRequiredTorUsecase(
        backupLookup.hasEncryptedBackup,
        preferences,
        tor,
      ),
    ),
    RestoreMissingDefaultSecretUsecase(
      secrets: secrets,
      recoveryWallets: inventory.recoveryWallets,
    ),
  );

  /// Decides what the app shows first (PIN gate, wallets or onboarding)
  /// before it is shown, while the host still covers startup. The first
  /// [scope] then opens on that destination instead of a loading screen.
  /// Idempotent; an unexpected error leaves the decision to the app.
  Future<void> prepare() => _preparing ??= () async {
    try {
      _prepared = await _prepareWalletStartup.execute(authenticated: false);
    } on Object catch (error, trace) {
      log.warning(
        'Startup decision deferred to the app',
        error: error,
        trace: trace,
      );
    }
  }();

  AppStartupBloc _createBloc() {
    final prepared = _prepared;
    _prepared = null;
    return AppStartupBloc(
      prepareWalletStartup: _prepareWalletStartup,
      restoreMissingDefaultSecretUsecase: _restoreMissingDefaultSecret,
      prepared: prepared,
    );
  }

  Widget scope({
    required Widget child,
    required void Function(BuildContext context) onWalletsReady,
  }) => BlocProvider(
    create: (_) {
      final bloc = _createBloc();
      if (bloc.state is AppStartupInitial) bloc.add(const AppStartupStarted());
      return bloc;
    },
    child: StartupDecisionListener(
      decided: _walletsReady,
      when: (state) =>
          state is AppStartupSuccess &&
          state.hasDefaultWallets &&
          !state.isPinCodeSet,
      // Wallet refreshes may notify other blocs: never during a build.
      afterFrame: true,
      onDecision: onWalletsReady,
      child: child,
    ),
  );

  static final _walletsReady = Expando<bool>('walletsReady');

  /// Whether the startup gate is showing its PIN challenge in this scope.
  static bool pinGateVisibleOf(BuildContext context) =>
      context.select((AppStartupBloc bloc) {
        final state = bloc.state;
        return state is AppStartupSuccess && state.isPinCodeSet;
      });

  Widget gate({
    required Widget app,
    required Widget splash,
    required Future<void> Function() onUnlocked,
    required void Function() openOnboarding,
    required LogsFacade Function() logs,
  }) => AppStartupWidget(
    app: app,
    splash: splash,
    onUnlocked: onUnlocked,
    openOnboarding: openOnboarding,
    logs: logs,
  );

  /// Access calls this only after it has authorized the inventory session.
  void completeUnlock(BuildContext context) =>
      context.read<AppStartupBloc>().add(const AppStartupUnlocked());
}
