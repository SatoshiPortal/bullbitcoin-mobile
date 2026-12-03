import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:provisioning/provisioning.dart';

import '../onboarding_failure.dart';
import '../onboarding_setup_progress.dart';

class CreateOnboardingWalletUsecase {
  final DefaultWalletProvisioning _defaultWallets;

  CreateOnboardingWalletUsecase({required this._defaultWallets});

  @useResult
  Future<Result<void, OnboardingFailure>> execute({
    DefaultWalletObserver? observer,
  }) async {
    final tracker = OnboardingSetupFailureTracker();
    return switch (await _defaultWallets.execute(
      observer: (event) {
        tracker.observe(event);
        observer?.call(event);
      },
    )) {
      Ok() => const Ok(null),
      Err(:final failure) => Err(tracker.failure(failure)),
    };
  }
}
