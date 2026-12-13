import 'dart:async';

import 'package:backup_metadata/backup_metadata.dart' show DriveBackupState;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_awake/screen_awake.dart';

import 'package:primitives/primitives.dart';

import '../domain/entities/recoverbull_flow.dart';
import '../domain/entities/encrypted_vault.dart';
import '../domain/entities/vault_provider.dart';
import '../domain/recoverbull_failure.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../presentation/vault_selection_machine.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/recoverbull_widgets.dart';
import '../widgets/vault_animation.dart';
import 'vault_completed_pages.dart';
import 'vault_data_backup_notice.dart';
import 'vault_selected_view.dart';

/// The password a new vault is sealed with, held only until it is sealed.
///
/// A holder rather than a string: the route that built the screen keeps its
/// arguments, so only a holder lets the screen actually forget the secret.
final class SealingPassword {
  String? _value;

  SealingPassword(String value) : _value = value;

  String? get value => _value;

  void forget() => _value = null;
}

/// Where to save a new vault, or where to read an existing one from.
class VaultProviderSelectionView extends StatefulWidget {
  /// Set only when creating a vault.
  final SealingPassword? password;
  final bool passphraseWarningAccepted;

  /// The user skipped the key server and will open the vault with its key.
  final bool vaultKeyOnly;

  const VaultProviderSelectionView({
    super.key,
    this.password,
    this.passphraseWarningAccepted = false,
    this.vaultKeyOnly = false,
  });

  @override
  State<VaultProviderSelectionView> createState() =>
      _VaultProviderSelectionViewState();
}

class _VaultProviderSelectionViewState
    extends State<VaultProviderSelectionView> {
  VaultProvider? _provider;
  int _attempt = 0;
  VaultSelectionState _selection = const VaultSelectionIdle();

  /// Set while this page creates the vault, so a key-server probe started
  /// elsewhere is not shown as vault creation.
  bool _creating = false;
  bool _connectingDrive = false;
  Object? _driveAttempt;
  VaultFlowCubit? _driveCubit;

  /// Set while the creation animation covers the page, until it has led on.
  bool _animating = false;

  /// The vault is already sealed and on the key server: only the write to the
  /// storage is retried.
  bool _resume = false;
  BullVaultProgress _progress = BullVaultProgress.working;
  BullVaultFailure? _failure;
  VaultCaption? _outcome;
  List<Widget> _actions = const [];
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Leaving the app before the vault is sealed forgets its password: the
    // user types it again rather than having it outlive the screen.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.paused &&
            state != AppLifecycleState.hidden) {
          return;
        }
        final password = widget.password;
        if (_creating ||
            _connectingDrive ||
            password == null ||
            password.value == null) {
          return;
        }
        password.forget();
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      },
    );
  }

  @override
  void dispose() {
    _forgetDriveAttempt();
    _attempt++;
    _selection = transitionVaultSelection(
      _selection,
      const VaultSelectionLeft(),
    );
    _lifecycle.dispose();
    widget.password?.forget();
    super.dispose();
  }

  void _forgetDriveAttempt() {
    if (_driveAttempt case final attempt?) {
      _driveCubit?.abandonDriveSaveAttempt(attempt);
    }
    _driveAttempt = null;
    _driveCubit = null;
  }

  Future<void> _select(VaultProvider provider) async {
    final cubit = context.read<VaultFlowCubit>();
    final flow = RecoverBullFlowScope.of(context).flow;
    if (flow == RecoverBullFlow.secureVault) {
      if (cubit.state.busy || _provider == provider) return;
      _forgetDriveAttempt();
      setState(() => _provider = provider);
      if (provider == VaultProvider.googleDrive) {
        final attempt = Object();
        _driveAttempt = attempt;
        _driveCubit = cubit;
        await cubit.readDriveDataDefault(attempt);
      }
      return;
    }
    final attempt = ++_attempt;
    _selection = transitionVaultSelection(
      _selection,
      VaultSelectionStarted(attempt, provider),
    );
    bool current() =>
        mounted &&
        _attempt == attempt &&
        ModalRoute.of(context)?.isCurrent == true;
    if (provider == VaultProvider.googleDrive) {
      final result = await cubit.openDriveList();
      if (!mounted || !current() || result == null) return;
      switch (result) {
        case Err(:final failure):
          _selection = transitionVaultSelection(
            _selection,
            VaultSelectionError(attempt, failure),
          );
        case Ok(:final value):
          _selection = transitionVaultSelection(
            _selection,
            VaultSelectionListed(attempt, value),
          );
      }
      if (_selection case VaultSelectionReading(:final file)) {
        final opened = await cubit.openDriveVault(file);
        if (!mounted || !current() || opened == null) return;
        _selection = transitionVaultSelection(_selection, switch (opened) {
          Ok(:final value) => VaultSelectionOpened(
            attempt,
            value.vault,
            driveAccount: value.account,
          ),
          Err(:final failure) => VaultSelectionError(attempt, failure),
        });
      }
    } else {
      final opened = await cubit.openPickedVault();
      if (!mounted || !current() || opened == null) return;
      _acceptOpening(attempt, opened);
    }
    if (!mounted || !current()) return;
    switch (_selection) {
      case VaultSelectionSelected(
        :final provider,
        :final vault,
        :final driveAccount,
      ):
        if (!cubit.adoptSelectedVault(vault, driveAccount: driveAccount)) {
          return;
        }
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VaultSelectedView(
                provider: provider,
                vaultKeyOnly: widget.vaultKeyOnly,
              ),
            ),
          ),
        );
      case VaultSelectionEmpty():
        BullSnackBar.show(
          context,
          message: context.loc.recoverbullGoogleDriveNoBackupsFound,
        );
      case VaultSelectionFailed(:final failure):
        BullSnackBar.show(context, message: failure.toTranslated(context));
      case VaultSelectionIdle() ||
          VaultSelectionCancelled() ||
          VaultSelectionOpening() ||
          VaultSelectionReading():
        break;
    }
  }

  Future<void> _continueCreation() async {
    final provider = _provider;
    final password = widget.password?.value;
    if (provider == null || password == null) return;
    final cubit = context.read<VaultFlowCubit>();
    if (_connectingDrive || cubit.state.busy) return;
    if (provider == VaultProvider.googleDrive && cubit.offersDriveData) {
      final attempt = _driveAttempt;
      if (attempt == null) return;
      _connectingDrive = true;
      final bool ready;
      try {
        ready = await cubit.prepareDriveSave(attempt);
      } finally {
        _connectingDrive = false;
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (!ready) {
        if (cubit.state.failure case final failure?) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
          cubit.clearFailure();
        }
        return;
      }
    }
    await _animateCreation(
      () => cubit.create(
        provider,
        password,
        passphraseWarningAccepted: widget.passphraseWarningAccepted,
      ),
    );
  }

  Widget _driveDataOptions(BuildContext context, VaultFlowState state) {
    final loc = context.loc;
    final cubit = context.read<VaultFlowCubit>();
    final destination =
        state.driveOffer?.choice?.state ?? state.localDriveDataDefault;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullSectionHeader(title: loc.recoverbullDriveBackupSection),
          BullListRow(
            title: loc.recoverbullDriveBackupSwitch,
            subtitle: loc.recoverbullDriveBackupSwitchDetail,
            trailing: BullSwitch(
              value: state.backUpDriveData,
              semanticLabel: loc.recoverbullDriveBackupSwitch,
              onChanged:
                  state.busy ||
                      (state.driveOffer != null &&
                          state.driveOffer?.choice == null)
                  ? null
                  : cubit.setBackUpDriveData,
            ),
          ),
          if (destination == DriveBackupState.elsewhere)
            BullNotice(
              title: loc.recoverbullDriveBackupElsewhere,
              body: loc.recoverbullDriveBackupMove,
              tone: BullNoticeTone.warning,
            ),
        ],
      ),
    );
  }

  void _acceptOpening(
    int attempt,
    Result<EncryptedVault, RecoverBullFailure> result,
  ) {
    _selection = transitionVaultSelection(_selection, switch (result) {
      Ok(:final value) => VaultSelectionOpened(attempt, value),
      Err(:final failure) => VaultSelectionError(attempt, failure),
    });
  }

  /// Plays the creation animation over [work], which creates the vault or,
  /// with [resume], saves a pending one again.
  Future<void> _animateCreation(
    Future<void> Function() work, {
    bool resume = false,
  }) async {
    final cubit = context.read<VaultFlowCubit>();
    setState(() {
      _creating = true;
      _animating = true;
      _resume = resume;
      _progress = BullVaultProgress.working;
      _failure = null;
      _outcome = null;
      _actions = const [];
    });
    await work();
    if (!mounted) return;
    // Once sealed, a retry saves the same vault and needs no password.
    if (cubit.state.hasPendingProviderSave || cubit.state.completion != null) {
      widget.password?.forget();
    }
    _settleCreation(cubit.state);
    setState(() => _creating = false);
  }

  /// Lets the animation reach what the creation ended with.
  void _settleCreation(VaultFlowState state) {
    final cubit = context.read<VaultFlowCubit>();
    final scope = RecoverBullFlowScope.of(context);
    final loc = context.loc;
    final completion = state.completion;
    final failure = state.failure;
    if (completion != null && failure == null) {
      // The animation ends on the created vault and leads to its test.
      setState(() {
        _progress = BullVaultProgress.done;
        _outcome = (
          title: loc.recoverbullEncryptedVaultCreated,
          description: loc.recoverbullTestBackupDescription,
        );
        _actions = [
          ...vaultCompletionNotices(context, completion),
          const VaultDataBackupNotice(),
          const Gap(16),
          BullButton.secondary(
            label: loc.recoverbullTestRecovery,
            onPressed: scope.onTestVault,
          ),
        ];
      });
      return;
    }
    // Closing the file picker is a choice, not an error: back on the page, the
    // pending save offers its retry.
    if (failure == null || failure is VaultCancelledFailure) {
      cubit.clearFailure();
      setState(() => _animating = false);
      return;
    }
    cubit.clearFailure();
    setState(() {
      _failure = vaultAnimationFailure(
        failure,
        storage: state.hasPendingProviderSave,
      );
      _outcome = (
        title: loc.recoverbullFailed,
        description: failure.toTranslated(context),
      );
      _actions = [
        BullButton.secondary(
          label: loc.recoverbullGotIt,
          onPressed: () => setState(() => _animating = false),
        ),
      ];
    });
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _forgetDriveAttempt();
    },
    child: _buildProviderPage(context),
  );

  Widget _buildProviderPage(BuildContext context) {
    final flow = RecoverBullFlowScope.of(context).flow;
    if (_animating) {
      final text = vaultAnimationText(context, BullVaultFlow.create);
      return VaultAnimationScaffold(
        child: ScreenAwakeScope(
          enabled: _creating,
          child: BullRecoverBullVault(
            flow: BullVaultFlow.create,
            progress: _progress,
            failure: _failure,
            steps: text.steps,
            captions: text.captions,
            outcome: _outcome,
            actions: _actions,
            resume: _resume,
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        leading: const RecoverBullBackButton(),
      ),
      bottomNavigationBar: flow == RecoverBullFlow.secureVault
          ? BlocBuilder<VaultFlowCubit, VaultFlowState>(
              builder: (context, state) => state.hasPendingProviderSave
                  ? const SizedBox.shrink()
                  : SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(BullSpacing.page),
                        child: BullButton.primary(
                          label: context.loc.recoverbullContinue,
                          onPressed: _provider == null || state.busy
                              ? null
                              : _continueCreation,
                        ),
                      ),
                    ),
            )
          : null,
      body: BlocBuilder<VaultFlowCubit, VaultFlowState>(
        builder: (context, state) {
          return ScreenAwakeScope(
            enabled: flow == RecoverBullFlow.secureVault && _creating,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  BullFadingLinearProgress(
                    trigger: state.busy,
                    backgroundColor: context.bull.surface,
                    foregroundColor: context.bull.primary,
                    height: 2,
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: BullSpacing.page,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Semantics(
                        header: true,
                        child: BullText(
                          context.loc.recoverbullSelectVaultProvider,
                          style: context.bullType.title,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: BullSpacing.page,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: BullSizes.touchTarget,
                        ),
                        child: const KeyServerStatusWidget(),
                      ),
                    ),
                  ),
                  if (state.hasPendingProviderSave)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          BullText(
                            context.loc.recoverbullPendingProviderSave,
                            style: context.bullType.body,
                            maxLines: 5,
                          ),
                          const Gap(16),
                          BullButton.secondary(
                            label: context.loc.recoverbullRetryProviderSave,
                            onPressed: (state.busy)
                                ? null
                                : () => _animateCreation(
                                    () => context
                                        .read<VaultFlowCubit>()
                                        .retryProviderSave(_provider),
                                    resume: true,
                                  ),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: IgnorePointer(
                        ignoring: state.busy,
                        child: VaultProviderSelector(
                          onProviderSelected: _select,
                          isChoice: flow == RecoverBullFlow.secureVault,
                          selected: _provider,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: GestureDetector(
                          onTap: () => BullBottomSheet.show<void>(
                            context: context,
                            child: const HowToDecideVaultLocation(),
                          ),
                          child: BullText(
                            context.loc.backupWalletHowToDecide,
                            style: context.bullType.subtitle
                                .copyWith(fontWeight: FontWeight.w700)
                                .copyWith(color: context.bull.primary),
                          ),
                        ),
                      ),
                    ),
                    if (flow == RecoverBullFlow.secureVault &&
                        _provider == VaultProvider.googleDrive &&
                        context.read<VaultFlowCubit>().offersDriveData)
                      _driveDataOptions(context, state),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class HowToDecideVaultLocation extends StatelessWidget {
  const HowToDecideVaultLocation({super.key});

  @override
  Widget build(BuildContext context) {
    final body = context.bullType.label.copyWith(height: 1.5);
    TextSpan recommendation(String title, String text) => TextSpan(
      style: context.bullType.body,
      children: [
        TextSpan(
          text: title,
          style: context.bullType.caption.copyWith(fontWeight: .bold),
        ),
        TextSpan(text: text, style: context.bullType.caption),
      ],
    );
    return FractionallySizedBox(
      heightFactor: 0.75,
      child: Container(
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(context.bullShapes.sheet),
          ),
        ),
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Column(
          mainAxisSize: .min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  const Spacer(),
                  BullText(
                    context.loc.backupWalletHowToDecideBackupModalTitle,
                    style: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: .center,
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Icon(Icons.close, color: context.bull.onSurface),
                  ),
                ],
              ),
            ),
            const Gap(32),
            Expanded(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      BullText(
                        context.loc.backupWalletHowToDecideVaultCloudSecurity,
                        style: body,
                        maxLines: 16,
                      ),
                      const Gap(32),
                      BullText(
                        context.loc.backupWalletHowToDecideVaultCustomLocation,
                        style: body,
                        maxLines: 16,
                      ),
                      const Gap(12),
                      RichText(
                        text: recommendation(
                          context
                              .loc
                              .backupWalletHowToDecideVaultCustomRecommendation,
                          context
                              .loc
                              .backupWalletHowToDecideVaultCustomRecommendationText,
                        ),
                      ),
                      const Gap(12),
                      RichText(
                        text: recommendation(
                          context
                              .loc
                              .backupWalletHowToDecideVaultCloudRecommendation,
                          context
                              .loc
                              .backupWalletHowToDecideVaultCloudRecommendationText,
                        ),
                      ),
                      const Gap(12),
                      BullText(
                        context.loc.backupWalletHowToDecideVaultMoreInfo,
                        style: body,
                      ),
                      const Gap(20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
