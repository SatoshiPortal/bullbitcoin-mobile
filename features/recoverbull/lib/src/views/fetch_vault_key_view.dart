import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:screen_awake/screen_awake.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/secrets.dart' show VaultKey;

import '../domain/entities/backup_settings.dart';
import '../domain/entities/recoverbull_flow.dart';
import '../domain/entities/vault_completion.dart';
import '../domain/entities/vault_recovery.dart';
import '../domain/recoverbull_failure.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import 'view_vault_key_view.dart';
import '../widgets/recoverbull_widgets.dart';
import '../widgets/vault_animation.dart';
import 'password_input_view.dart';
import 'vault_completed_pages.dart';
import 'vault_data_backup_notice.dart';
import 'vault_data_restore_notice.dart';

/// Recovery network, or null when the flow does not restore wallets.
Result<BitcoinNetwork?, RecoverBullFailure> _network(BuildContext context) {
  final scope = RecoverBullFlowScope.of(context);
  if (scope.flow != RecoverBullFlow.recoverVault) return const Ok(null);
  return switch (scope.presentation.network) {
    Ok(:final value) => Ok(value),
    Err(:final failure) => Err(failure),
  };
}

/// Shows where a finished verification or recovery leads.
Future<void> _showCompletion(BuildContext context, VaultCompletion completion) {
  final scope = RecoverBullFlowScope.of(context);
  if (completion.recovery is VaultRecovered &&
      completion.warning == null &&
      context.read<VaultFlowCubit>().state.driveRestore == null &&
      scope.onRecovered != null) {
    scope.onRecovered?.call();
    return Future.value();
  }
  return Navigator.of(context).pushReplacement(
    MaterialPageRoute<void>(
      builder: (_) => VaultVerifiedView(completion: completion),
    ),
  );
}

void _showFailure(BuildContext context, RecoverBullFailure failure) {
  BullSnackBar.show(context, message: failure.toTranslated(context));
  context.read<VaultFlowCubit>().clearFailure();
  // Only the user can fix their own proxy, in Tor settings.
  if (failure is ExternalTorProxyUnavailableFailure) {
    RecoverBullFlowScope.of(context).onOpenTorSettings?.call();
  }
}

/// What a vault-key fetch ended with; the progress page navigates from it.
sealed class VaultKeyOutcome {
  const VaultKeyOutcome();
}

final class _Failed extends VaultKeyOutcome {
  final RecoverBullFailure failure;
  const _Failed(this.failure);
}

final class _InvalidKey extends VaultKeyOutcome {
  const _InvalidKey();
}

final class _Revealed extends VaultKeyOutcome {
  final VaultKey key;
  const _Revealed(this.key);
}

final class _NeedsPassphrase extends VaultKeyOutcome {
  final VaultKey key;
  final BackupSettings? settings;
  final BitcoinNetwork? network;
  const _NeedsPassphrase(this.key, this.settings, this.network);
}

final class _Completed extends VaultKeyOutcome {
  final VaultCompletion completion;
  const _Completed(this.completion);
}

final class _Nothing extends VaultKeyOutcome {
  const _Nothing();
}

/// Starts the fetch as soon as the secret is submitted, then tests, restores
/// or reveals; the entered secret is not retained once the call is made.
///
/// [keyReady] turns true once the key server has answered with the vault key,
/// so the animation can move past that step.
Future<VaultKeyOutcome> startVaultKeyFetch(
  BuildContext context, {
  required String input,
  required InputType inputType,
  ValueNotifier<bool>? keyReady,
}) async {
  final cubit = context.read<VaultFlowCubit>();
  final flow = RecoverBullFlowScope.of(context).flow;
  final BitcoinNetwork? network;
  switch (_network(context)) {
    case Err(:final failure):
      return _Failed(failure);
    case Ok(:final value):
      network = value;
  }

  VaultKey? key;
  BackupSettings? settings;
  if (inputType == InputType.vaultKey) {
    try {
      key = VaultKey(input);
    } on FormatException {
      return const _InvalidKey();
    }
    await cubit.manual(key, network);
  } else if (flow == RecoverBullFlow.viewVaultKey) {
    final revealed = await cubit.reveal(input);
    if (revealed != null) {
      keyReady?.value = true;
      return _Revealed(revealed);
    }
  } else {
    final recovered = await cubit.verificationKey(input);
    if (recovered != null) {
      keyReady?.value = true;
      key = recovered.key;
      settings = recovered.settings;
      await cubit.manual(key, network, capturedSettings: settings);
    }
  }

  final state = cubit.state;
  if (state.failure is VaultPassphraseRequiredFailure && key != null) {
    cubit.clearFailure();
    return _NeedsPassphrase(key, settings, network);
  }
  if (state.failure case final failure?) return _Failed(failure);
  if (state.completion case final completion?) return _Completed(completion);
  return const _Nothing();
}

/// Plays the vault animation while the vault key is fetched and the vault
/// opened, then leads to the outcome once the animation has reached it.
class FetchVaultKeyView extends StatefulWidget {
  final Future<VaultKeyOutcome> outcome;

  /// Turns true when the key server has answered; null when no key server is
  /// involved or nobody reports it.
  final ValueListenable<bool>? keyReady;

  /// The user typed the vault key: only the vault half is animated.
  final bool withVaultKey;

  const FetchVaultKeyView({
    super.key,
    required this.outcome,
    this.keyReady,
    this.withVaultKey = false,
  });

  @override
  State<FetchVaultKeyView> createState() => _FetchVaultKeyViewState();
}

class _FetchVaultKeyViewState extends State<FetchVaultKeyView> {
  BullVaultProgress _progress = BullVaultProgress.working;
  BullVaultFailure? _failure;
  VaultCaption? _outcome;
  List<Widget> _actions = const [];

  /// The final action, pinned once the outcome is on screen.
  Widget? _footer;

  /// What to do once the animation has reached the outcome, if anything.
  Future<void> Function()? _next;
  bool _finished = false;

  /// The wallet is imported: [_next] must run even if the user goes back.
  bool _committed = false;

  @override
  void initState() {
    super.initState();
    widget.keyReady?.addListener(_onKeyReady);
    if (widget.keyReady?.value ?? false) _progress = BullVaultProgress.keyReady;
    unawaited(widget.outcome.then(_show));
  }

  @override
  void dispose() {
    widget.keyReady?.removeListener(_onKeyReady);
    super.dispose();
  }

  void _onKeyReady() {
    if (!mounted || widget.keyReady?.value != true) return;
    if (_progress == BullVaultProgress.working) {
      setState(() => _progress = BullVaultProgress.keyReady);
    }
  }

  BullVaultFlow get _flow {
    final flow = RecoverBullFlowScope.of(context).flow;
    return switch ((flow, widget.withVaultKey)) {
      (RecoverBullFlow.viewVaultKey, _) => BullVaultFlow.revealKey,
      (RecoverBullFlow.recoverVault, true) => BullVaultFlow.unlockWithKey,
      (RecoverBullFlow.recoverVault, false) => BullVaultFlow.recover,
      (_, true) => BullVaultFlow.verifyWithKey,
      (_, false) => BullVaultFlow.test,
    };
  }

  void _show(VaultKeyOutcome outcome) {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final scope = RecoverBullFlowScope.of(context);
    final loc = context.loc;
    switch (outcome) {
      case _Failed(:final failure):
        context.read<VaultFlowCubit>().clearFailure();
        setState(() {
          _failure = vaultAnimationFailure(failure);
          _outcome = (
            title: loc.recoverbullFailed,
            description: failure.toTranslated(context),
          );
          _actions = const [];
          _footer = BullButton.primary(
            label: loc.recoverbullRetry,
            onPressed: () {
              navigator.pop();
              // Only the user can fix their own proxy, in Tor settings.
              if (failure is ExternalTorProxyUnavailableFailure) {
                scope.onOpenTorSettings?.call();
              }
            },
          );
        });
      case _InvalidKey():
        BullSnackBar.show(
          context,
          message: loc.recoverbullErrorInvalidCredentials,
        );
        navigator.pop();
      case _Revealed(:final key):
        _settle(BullVaultProgress.done, () async {
          await navigator.pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => ViewVaultKeyView(
                vaultKey: key,
                copiedMessage: scope.copiedMessage,
              ),
            ),
          );
        });
      case _NeedsPassphrase(:final key, :final settings, :final network):
        _settle(BullVaultProgress.vaultOpened, () async {
          await navigator.pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => PassphraseView(
                vaultKey: key,
                settings: settings,
                network: network,
              ),
            ),
          );
        });
      case _Completed(:final completion):
        _complete(completion);
      case _Nothing():
        navigator.pop();
    }
  }

  void _complete(VaultCompletion completion) {
    final navigator = Navigator.of(context);
    final scope = RecoverBullFlowScope.of(context);
    final loc = context.loc;
    final recovered = completion.recovery != null;
    final withData =
        recovered && context.read<VaultFlowCubit>().state.driveRestore != null;
    if (completion.recovery is VaultRecovered &&
        completion.warning == null &&
        !withData &&
        scope.onRecovered != null) {
      setState(() {
        _outcome = (title: loc.recoverbullBackupRestored, description: '');
      });
      _settle(
        BullVaultProgress.done,
        () async => scope.onRecovered?.call(),
        committed: true,
      );
      return;
    }
    // The seed is imported but its wallets are missing: that screen lets the
    // user retry.
    if (completion.recovery is VaultRecoveryNeedsWallets) {
      _settle(BullVaultProgress.done, () async {
        await navigator.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => VaultVerifiedView(completion: completion),
          ),
        );
      }, committed: true);
      return;
    }
    setState(() {
      _progress = BullVaultProgress.done;
      _outcome = (
        title: recovered
            ? withData
                  ? loc.recoverbullStepWalletRecovered
                  : loc.recoverbullBackupRestored
            : loc.recoverbullTestCompletedTitle,
        description: recovered
            ? withData
                  ? loc.recoverbullDriveRestoreWalletDetail
                  : ''
            : loc.recoverbullTestSuccessDescription,
      );
      _actions = [
        ...vaultCompletionNotices(context, completion),
        if (withData) const VaultDataRestoreNotice(),
        if (withData) const VaultDataBackupNotice(),
      ];
      _footer = BlocBuilder<VaultFlowCubit, VaultFlowState>(
        buildWhen: (previous, current) =>
            previous.driveRestore != current.driveRestore ||
            previous.driveBackup != current.driveBackup,
        builder: (context, _) => BullButton.primary(
          label: loc.recoverbullGotIt,
          // The result is final only once the data operation has ended.
          onPressed: context.read<VaultFlowCubit>().dataOperationPending
              ? null
              : () => recovered
                    ? (scope.onRecovered ?? scope.onFinished)()
                    : scope.onFinished(),
        ),
      );
    });
  }

  /// Records the outcome; [next] runs once the animation has shown it.
  void _settle(
    BullVaultProgress progress,
    Future<void> Function() next, {
    bool committed = false,
  }) {
    setState(() {
      _progress = progress;
      _next = next;
      _committed = committed;
    });
    if (_finished) unawaited(_runNext());
  }

  void _onFinished() {
    if (mounted) setState(() => _finished = true);
    _finished = true;
    unawaited(_runNext());
  }

  Future<void> _runNext() async {
    final next = _next;
    if (next == null || !mounted) return;
    setState(() => _next = null);
    await next();
  }

  @override
  Widget build(BuildContext context) {
    final flow = _flow;
    final text = vaultAnimationText(context, flow);
    return VaultAnimationScaffold(
      footer: _outcome != null && _finished ? _footer : null,
      // The outcome is committed: going back skips to what follows instead
      // of dropping it.
      onBack: _committed && _next != null ? () => unawaited(_runNext()) : null,
      child: ScreenAwakeScope(
        enabled: _failure == null && _outcome == null,
        child: BullRecoverBullVault(
          flow: flow,
          progress: _progress,
          failure: _failure,
          steps: text.steps,
          captions: text.captions,
          outcome: _outcome,
          onFinished: _onFinished,
          actions: _actions,
        ),
      ),
    );
  }
}

/// Asks for the BIP39 passphrase the vault does not contain.
class PassphraseView extends StatefulWidget {
  final VaultKey vaultKey;
  final BackupSettings? settings;
  final BitcoinNetwork? network;

  const PassphraseView({
    super.key,
    required this.vaultKey,
    required this.settings,
    required this.network,
  });

  @override
  State<PassphraseView> createState() => _PassphraseViewState();
}

class _PassphraseViewState extends State<PassphraseView> with PrivacyScreen {
  late Future<bool> _protection;
  String _passphrase = '';
  int _attempt = 0;
  String? _error;
  bool _confirmWithout = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _protection = enableScreenPrivacy();
    // Leaving the app drops the fetched key and the typed passphrase: the user
    // starts again from the password rather than finding them on return.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.paused &&
            state != AppLifecycleState.hidden) {
          return;
        }
        if (!mounted || context.read<VaultFlowCubit>().state.busy) return;
        setState(() => _passphrase = '');
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      },
    );
  }

  void _retryPrivacy() {
    final protection = enableScreenPrivacy();
    setState(() {
      _protection = protection;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _passphrase = '';
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  Future<void> _submit({bool without = false}) async {
    final cubit = context.read<VaultFlowCubit>();
    if (cubit.state.busy) return;
    final candidate = without ? '' : _passphrase;
    setState(() {
      _passphrase = '';
      _attempt++;
      _error = null;
      _confirmWithout = false;
    });
    await cubit.manual(
      widget.vaultKey,
      widget.network,
      passphrase: candidate,
      allowUnverified: without,
      capturedSettings: widget.settings,
    );
    if (!mounted) return;
    final state = cubit.state;
    if (state.failure is VaultPassphraseRequiredFailure) {
      cubit.clearFailure();
      setState(() => _error = context.loc.recoverbullPassphraseMismatch);
      return;
    }
    // Any other failure invalidates this key: start again from the password.
    if (state.failure case final failure?) {
      _showFailure(context, failure);
      Navigator.of(context).pop();
      return;
    }
    if (state.completion case final completion?) {
      await _showCompletion(context, completion);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recovering =
        RecoverBullFlowScope.of(context).flow == RecoverBullFlow.recoverVault;
    return Scaffold(
      appBar: RecoverBullAppBar(
        title: context.loc.recoverbullPassphraseRequired,
      ),
      body: BullScreenPrivacyGate(
        protection: _protection,
        protectionGranted: screenPrivacyPermitted,
        protectionChanges: screenPrivacyChanges,
        unavailableMessage: context.loc.recoverbullUnexpectedError,
        retryLabel: context.loc.recoverbullRetry,
        onRetry: () => _retryPrivacy(),
        builder: (context) => BlocBuilder<VaultFlowCubit, VaultFlowState>(
          builder: (context, state) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                BullText(
                  context.loc.recoverbullPassphraseNotVaultPassword,
                  textAlign: .center,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                  maxLines: 4,
                ),
                const Gap(16),
                BullSecretTextInput(
                  key: ValueKey(_attempt),
                  label: context.loc.recoverbullPassphraseRequired,
                  onChanged: (value) => setState(() => _passphrase = value),
                  showLabel: context.loc.recoverbullPassphraseShow,
                  hideLabel: context.loc.recoverbullPassphraseHide,
                ),
                if (_passphrase.trim() != _passphrase) ...[
                  const Gap(8),
                  BullText(
                    context.loc.recoverbullPassphraseWhitespace,
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.warning),
                    maxLines: 3,
                  ),
                ],
                if (_error case final error?) ...[
                  const Gap(8),
                  Semantics(
                    liveRegion: true,
                    child: BullText(
                      error,
                      style: context.bullType.label
                          .copyWith(fontWeight: FontWeight.w400)
                          .copyWith(color: context.bull.error),
                      maxLines: 4,
                    ),
                  ),
                ],
                const Gap(24),
                if (state.busy)
                  RecoverBullProgress(title: context.loc.recoverbullPleaseWait)
                else ...[
                  if (recovering && _confirmWithout)
                    BullButton.secondary(
                      label: context.loc.recoverbullPassphraseVerify,
                      onPressed: _submit,
                    )
                  else
                    BullButton.primary(
                      label: context.loc.recoverbullPassphraseVerify,
                      onPressed: _submit,
                    ),
                  if (recovering) ...[
                    const Gap(12),
                    if (!_confirmWithout)
                      BullButton.secondary(
                        label: context.loc.recoverbullContinueWithoutPassphrase,
                        onPressed: () => setState(() => _confirmWithout = true),
                      )
                    else ...[
                      BullInfoCard(
                        description: context
                            .loc
                            .recoverbullContinueWithoutPassphraseWarning,
                        tagColor: context.bull.warning,
                        bgColor: context.bull.warningContainer,
                      ),
                      const Gap(12),
                      Row(
                        children: [
                          Expanded(
                            child: BullButton.secondary(
                              label: context.loc.recoverbullSettingsCancel,
                              onPressed: () =>
                                  setState(() => _confirmWithout = false),
                            ),
                          ),
                          const Gap(8),
                          Expanded(
                            child: BullButton.primary(
                              label: context.loc.recoverbullConfirm,
                              onPressed: () => _submit(without: true),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
                const Gap(24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
