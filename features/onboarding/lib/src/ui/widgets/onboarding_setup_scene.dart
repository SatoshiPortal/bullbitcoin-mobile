import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:provisioning/provisioning.dart' show DefaultWalletChain;

import '../../domain/onboarding_setup_progress.dart';
import '../../domain/onboarding_failure.dart';
import '../../onboarding_l10n.dart';
import '../../presentation/bloc/onboarding_bloc.dart';

final class OnboardingSetupScene extends StatelessWidget {
  const OnboardingSetupScene({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<OnboardingBloc>().state;
    final observed = state.setupProgress;
    final loc = context.loc;
    final failure = state.failure;
    final failedStage = failure is OnboardingWalletSetupFailure
        ? failure.stage
        : null;
    final failed = state.onboardingStepStatus == OnboardingStepStatus.failed;
    BullSetupAccountState account(
      OnboardingChainProgress value,
      OnboardingWalletSetupStage stage,
    ) => failed && failedStage == stage
        ? BullSetupAccountState.failed
        : switch (value) {
            OnboardingChainProgress.absent => BullSetupAccountState.absent,
            OnboardingChainProgress.existing => BullSetupAccountState.ready,
            OnboardingChainProgress.creating => BullSetupAccountState.creating,
            OnboardingChainProgress.ready => BullSetupAccountState.ready,
          };
    final backup = switch (observed.backup) {
      OnboardingBackupProgress.none => BullSetupBackupState.none,
      OnboardingBackupProgress.active => BullSetupBackupState.active,
      OnboardingBackupProgress.done => BullSetupBackupState.done,
      OnboardingBackupProgress.failed => BullSetupBackupState.failed,
    };
    final scene = BullWalletSetupScene(
      accounts: [
        for (final chain in DefaultWalletChain.values)
          switch (chain) {
            DefaultWalletChain.bitcoin => BullSetupAccount(
              id: 'bitcoin',
              label: loc.setupBitcoin,
              accent: BullSetupAccent.orange,
              state: account(
                observed.bitcoin,
                OnboardingWalletSetupStage.bitcoin,
              ),
            ),
            DefaultWalletChain.liquid => BullSetupAccount(
              id: 'liquid',
              label: loc.setupLiquid,
              accent: BullSetupAccent.teal,
              state: account(
                observed.liquid,
                OnboardingWalletSetupStage.liquid,
              ),
            ),
          },
      ],
      secretState: failed && failedStage == OnboardingWalletSetupStage.secret
          ? BullSetupSecretState.failed
          : observed.secretReady
          ? BullSetupSecretState.resolved
          : BullSetupSecretState.absent,
      backup: backup,
      walletLabel: loc.setupSecret,
      backupLabel: loc.setupBackup,
    );
    final status = state.isSuccess
        ? loc.setupReady
        : failed
        ? switch (failedStage) {
            OnboardingWalletSetupStage.secret => loc.setupSecretPaused,
            OnboardingWalletSetupStage.bitcoin => loc.setupBitcoinPaused,
            OnboardingWalletSetupStage.liquid => loc.setupLiquidPaused,
            null => loc.setupBackupPaused,
          }
        : loc.setupSettingUpWallet;
    final bitcoinReady =
        observed.bitcoin == OnboardingChainProgress.existing ||
        observed.bitcoin == OnboardingChainProgress.ready;
    final liquidReady =
        observed.liquid == OnboardingChainProgress.existing ||
        observed.liquid == OnboardingChainProgress.ready;
    var completed = 0;
    if (observed.secretReady) {
      completed = 1;
      if (bitcoinReady) {
        completed = 2;
        if (liquidReady) {
          completed = 3;
          if (state.isRecovery &&
              observed.backup == OnboardingBackupProgress.done) {
            completed = 4;
          }
        }
      }
    }
    final steps = [
      loc.setupSecret,
      loc.setupBitcoin,
      loc.setupLiquid,
      if (state.isRecovery) loc.setupBackup,
    ];
    final failedAt = failed
        ? switch (failedStage) {
            OnboardingWalletSetupStage.secret => 0,
            OnboardingWalletSetupStage.bitcoin => 1,
            OnboardingWalletSetupStage.liquid => 2,
            null => 3,
          }
        : null;
    return BullPaymentTransition(
      network: BullPaymentNetwork.walletSetup,
      phase: state.isSuccess
          ? BullPaymentPhase.success
          : failed
          ? BullPaymentPhase.failed
          : BullPaymentPhase.sending,
      progress: BullPaymentProgress(
        steps: steps,
        completed: completed,
        failedAt: failedAt,
        setup: scene,
      ),
      status: status,
      bottom: failed
          ? BullButton.secondary(
              label: loc.setupBack,
              size: BullButtonSize.small,
              onPressed: () {
                final recovery = state.isRecovery;
                context.read<OnboardingBloc>().add(const OnboardingGoBack());
                if (recovery) context.pop();
              },
            )
          : null,
      onDone: () => context.read<OnboardingBloc>().setupAnimationDone(),
    );
  }
}
