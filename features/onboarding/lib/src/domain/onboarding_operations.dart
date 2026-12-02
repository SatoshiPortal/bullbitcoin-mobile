import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:primitives/primitives.dart';
import 'package:provisioning/provisioning.dart';

import 'onboarding_failure.dart';
import 'onboarding_setup_progress.dart';

typedef CreateOnboardingWallet =
    Future<Result<void, OnboardingFailure>> Function({
      DefaultWalletObserver? observer,
    });
typedef RecoverOnboardingWallet =
    Future<Result<void, OnboardingFailure>> Function({
      required List<String> mnemonicWords,
      required Language language,
      required String passphrase,
      DefaultWalletObserver? observer,
      void Function(OnboardingBackupProgress)? onBackup,
    });
