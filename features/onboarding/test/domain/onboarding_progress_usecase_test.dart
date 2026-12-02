import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:flutter_test/flutter_test.dart';
import 'package:onboarding/onboarding.dart';
import 'package:onboarding/src/domain/onboarding_setup_progress.dart';
import 'package:onboarding/src/domain/usecases/complete_physical_backup_verification_usecase.dart';
import 'package:onboarding/src/domain/usecases/create_onboarding_wallet_usecase.dart';
import 'package:onboarding/src/domain/usecases/recover_onboarding_wallet_usecase.dart';
import 'package:primitives/primitives.dart';
import 'package:provisioning/provisioning.dart';
import 'package:secrets/secrets.dart';

final class _Defaults implements DefaultWalletProvisioning {
  @override
  Future<Result<List<WalletRegistration>, DefaultWalletFailure>> execute({
    List<String>? mnemonicWords,
    bip39.Language? language,
    Secret? secret,
    String passphrase = '',
    NetworkEnv? expectedNetwork,
    DefaultWalletObserver? observer,
  }) async {
    observer?.call(const DefaultWalletSecretReady());
    observer?.call(const DefaultWalletCreating(DefaultWalletChain.bitcoin));
    return const Ok([]);
  }
}

final class _Backup implements CompletePhysicalBackupVerificationUsecase {
  final bool fail;
  _Backup({required this.fail});

  @override
  Future<Result<void, OnboardingFailure>> execute(
    List<WalletRegistration> wallets,
  ) async =>
      fail ? const Err(OnboardingBackupVerificationFailure()) : const Ok(null);
}

final class _FailingDefaults implements DefaultWalletProvisioning {
  final DefaultWalletFailure cause;
  final List<DefaultWalletProgress> events;
  _FailingDefaults(this.cause, this.events);

  @override
  Future<Result<List<WalletRegistration>, DefaultWalletFailure>> execute({
    List<String>? mnemonicWords,
    bip39.Language? language,
    Secret? secret,
    String passphrase = '',
    NetworkEnv? expectedNetwork,
    DefaultWalletObserver? observer,
  }) async {
    for (final event in events) {
      observer?.call(event);
    }
    return Err(cause);
  }
}

void main() {
  for (final (cause, events, expected) in [
    (
      const DefaultWalletSecretFailure(),
      <DefaultWalletProgress>[],
      OnboardingWalletSetupStage.secret,
    ),
    (const DefaultWalletStorageFailure(), <DefaultWalletProgress>[], null),
    (
      const DefaultWalletStorageFailure(),
      <DefaultWalletProgress>[
        const DefaultWalletCreating(DefaultWalletChain.bitcoin),
      ],
      OnboardingWalletSetupStage.bitcoin,
    ),
    (
      const DefaultWalletStorageFailure(),
      <DefaultWalletProgress>[
        const DefaultWalletCreating(DefaultWalletChain.liquid),
      ],
      OnboardingWalletSetupStage.liquid,
    ),
    (
      const DefaultWalletStorageFailure(),
      <DefaultWalletProgress>[
        const DefaultWalletCreating(DefaultWalletChain.bitcoin),
        const DefaultWalletReady(DefaultWalletChain.bitcoin),
      ],
      null,
    ),
  ]) {
    test('create and recovery attribute $cause after $events', () async {
      final defaults = _FailingDefaults(cause, events);
      final create = await CreateOnboardingWalletUsecase(
        defaultWallets: defaults,
      ).execute();
      final recover =
          await RecoverOnboardingWalletUsecase(
            defaultWallets: defaults,
            completePhysicalBackupVerificationUsecase: _Backup(fail: false),
          ).execute(
            mnemonicWords: const ['fixture'],
            language: bip39.Language.english,
          );
      for (final result in [create, recover]) {
        expect(result, isA<Err<void, OnboardingFailure>>());
        if (result case Err(:final failure)) {
          expect((failure as OnboardingWalletSetupFailure).stage, expected);
        }
      }
    });
  }
  test('creation forwards observations from default provisioning', () async {
    final events = <DefaultWalletProgress>[];
    final result = await CreateOnboardingWalletUsecase(
      defaultWallets: _Defaults(),
    ).execute(observer: events.add);
    expect(result, isA<Ok>());
    expect(events.map((event) => event.runtimeType), [
      DefaultWalletSecretReady,
      DefaultWalletCreating,
    ]);
  });

  for (final fail in [false, true]) {
    test(
      'recovery reports backup ${fail ? 'failure' : 'completion'}',
      () async {
        final backup = <OnboardingBackupProgress>[];
        final events = <DefaultWalletProgress>[];
        final result =
            await RecoverOnboardingWalletUsecase(
              defaultWallets: _Defaults(),
              completePhysicalBackupVerificationUsecase: _Backup(fail: fail),
            ).execute(
              mnemonicWords: const ['fixture'],
              language: bip39.Language.english,
              observer: events.add,
              onBackup: backup.add,
            );
        expect(events, hasLength(2));
        expect(backup, [
          OnboardingBackupProgress.active,
          fail
              ? OnboardingBackupProgress.failed
              : OnboardingBackupProgress.done,
        ]);
        expect(result, fail ? isA<Err>() : isA<Ok>());
      },
    );
  }
}
