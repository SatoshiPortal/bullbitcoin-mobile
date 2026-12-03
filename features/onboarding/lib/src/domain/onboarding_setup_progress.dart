import 'package:provisioning/provisioning.dart';

import 'onboarding_failure.dart';

/// Attributes only failures proven by the result or the last observation.
final class OnboardingSetupFailureTracker {
  DefaultWalletProgress? _last;

  void observe(DefaultWalletProgress event) => _last = event;

  OnboardingWalletSetupFailure failure(DefaultWalletFailure cause) {
    // Secret is identified only by its typed failure. A chain is attributable
    // only while its Creating observation is the last, before Ready.
    if (cause is DefaultWalletSecretFailure) {
      return const OnboardingWalletSetupFailure(
        stage: OnboardingWalletSetupStage.secret,
      );
    }
    return OnboardingWalletSetupFailure(
      stage: switch (_last) {
        DefaultWalletCreating(chain: DefaultWalletChain.bitcoin) =>
          OnboardingWalletSetupStage.bitcoin,
        DefaultWalletCreating(chain: DefaultWalletChain.liquid) =>
          OnboardingWalletSetupStage.liquid,
        _ => null,
      },
    );
  }
}

enum OnboardingChainProgress { absent, existing, creating, ready }

enum OnboardingBackupProgress { none, active, done, failed }

/// Only non-secret observations made during the current onboarding attempt.
final class OnboardingSetupProgress {
  final OnboardingChainProgress bitcoin;
  final OnboardingChainProgress liquid;
  final bool secretReady;
  final OnboardingBackupProgress backup;

  const OnboardingSetupProgress({
    this.bitcoin = OnboardingChainProgress.absent,
    this.liquid = OnboardingChainProgress.absent,
    this.secretReady = false,
    this.backup = OnboardingBackupProgress.none,
  });

  OnboardingSetupProgress observe(DefaultWalletProgress event) {
    final observation = switch (event) {
      DefaultWalletExisting(:final chain) => (
        chain,
        OnboardingChainProgress.existing,
      ),
      DefaultWalletCreating(:final chain) => (
        chain,
        OnboardingChainProgress.creating,
      ),
      DefaultWalletReady(:final chain) => (
        chain,
        OnboardingChainProgress.ready,
      ),
      DefaultWalletSecretReady() => null,
    };
    if (observation == null) return copy(secretReady: true);
    final (chain, state) = observation;
    return chain == DefaultWalletChain.bitcoin
        ? copy(bitcoin: state)
        : copy(liquid: state);
  }

  OnboardingSetupProgress copy({
    OnboardingChainProgress? bitcoin,
    OnboardingChainProgress? liquid,
    bool? secretReady,
    OnboardingBackupProgress? backup,
  }) => OnboardingSetupProgress(
    bitcoin: bitcoin ?? this.bitcoin,
    liquid: liquid ?? this.liquid,
    secretReady: secretReady ?? this.secretReady,
    backup: backup ?? this.backup,
  );

  @override
  bool operator ==(Object other) =>
      other is OnboardingSetupProgress &&
      bitcoin == other.bitcoin &&
      liquid == other.liquid &&
      secretReady == other.secretReady &&
      backup == other.backup;

  @override
  int get hashCode => Object.hash(bitcoin, liquid, secretReady, backup);
}
