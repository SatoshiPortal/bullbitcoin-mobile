import 'package:flutter_test/flutter_test.dart';
import 'package:onboarding/src/domain/onboarding_failure.dart';
import 'package:onboarding/src/domain/onboarding_setup_progress.dart';
import 'package:provisioning/provisioning.dart';

void main() {
  test('only observed failures are attributed to a setup stage', () {
    final tracker = OnboardingSetupFailureTracker();
    expect(tracker.failure(const DefaultWalletStorageFailure()).stage, isNull);
    expect(
      tracker.failure(const DefaultWalletSecretFailure()).stage,
      OnboardingWalletSetupStage.secret,
    );
    tracker.observe(const DefaultWalletSecretReady());
    expect(tracker.failure(const DefaultWalletStorageFailure()).stage, isNull);
    tracker.observe(const DefaultWalletCreating(DefaultWalletChain.bitcoin));
    expect(
      tracker.failure(const DefaultWalletStorageFailure()).stage,
      OnboardingWalletSetupStage.bitcoin,
    );
    tracker.observe(const DefaultWalletReady(DefaultWalletChain.bitcoin));
    expect(tracker.failure(const DefaultWalletCreationFailure()).stage, isNull);
    tracker.observe(const DefaultWalletCreating(DefaultWalletChain.liquid));
    expect(
      tracker.failure(const DefaultWalletCreationFailure()).stage,
      OnboardingWalletSetupStage.liquid,
    );
    tracker.observe(const DefaultWalletReady(DefaultWalletChain.liquid));
    expect(
      tracker.failure(const DefaultWalletUnexpectedFailure()).stage,
      isNull,
    );
  });
}
