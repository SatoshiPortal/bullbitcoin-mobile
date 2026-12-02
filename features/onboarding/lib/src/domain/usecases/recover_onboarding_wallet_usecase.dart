import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:provisioning/provisioning.dart';

import '../onboarding_failure.dart';
import '../onboarding_setup_progress.dart';
import 'complete_physical_backup_verification_usecase.dart';

class RecoverOnboardingWalletUsecase {
  final DefaultWalletProvisioning _defaultWallets;
  final CompletePhysicalBackupVerificationUsecase
  _completePhysicalBackupVerificationUsecase;

  RecoverOnboardingWalletUsecase({
    required this._defaultWallets,
    required this._completePhysicalBackupVerificationUsecase,
  });

  @useResult
  Future<Result<void, OnboardingFailure>> execute({
    required List<String> mnemonicWords,
    required Language language,
    String passphrase = '',
    DefaultWalletObserver? observer,
    void Function(OnboardingBackupProgress)? onBackup,
  }) async {
    final tracker = OnboardingSetupFailureTracker();
    final restored = await _defaultWallets.execute(
      mnemonicWords: mnemonicWords,
      language: language,
      passphrase: passphrase,
      observer: (event) {
        tracker.observe(event);
        observer?.call(event);
      },
    );
    void notify(OnboardingBackupProgress value) {
      try {
        onBackup?.call(value);
      } catch (_) {}
    }

    switch (restored) {
      case Err(:final failure):
        return Err(tracker.failure(failure));
      case Ok(value: final wallets):
        notify(OnboardingBackupProgress.active);
        final result = await _completePhysicalBackupVerificationUsecase.execute(
          wallets,
        );
        notify(
          result is Ok
              ? OnboardingBackupProgress.done
              : OnboardingBackupProgress.failed,
        );
        return result;
    }
  }
}
