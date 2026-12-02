import 'package:flutter_test/flutter_test.dart';
import 'package:onboarding/src/domain/onboarding_setup_progress.dart';
import 'package:provisioning/provisioning.dart';

void main() {
  test('progress snapshots have value equality', () {
    final first = const OnboardingSetupProgress().copy(secretReady: true);
    final second = const OnboardingSetupProgress(secretReady: true);
    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(first, isNot(const OnboardingSetupProgress()));
  });

  test('observes chain states independently without retaining wallet data', () {
    var progress = const OnboardingSetupProgress();
    progress = progress.observe(
      const DefaultWalletExisting(DefaultWalletChain.liquid),
    );
    progress = progress.observe(const DefaultWalletSecretReady());
    progress = progress.observe(
      const DefaultWalletCreating(DefaultWalletChain.bitcoin),
    );
    expect(progress.liquid, OnboardingChainProgress.existing);
    expect(progress.bitcoin, OnboardingChainProgress.creating);
    expect(progress.secretReady, isTrue);
    progress = progress.observe(
      const DefaultWalletReady(DefaultWalletChain.bitcoin),
    );
    expect(progress.bitcoin, OnboardingChainProgress.ready);
    expect(progress.liquid, OnboardingChainProgress.existing);
  });
}
