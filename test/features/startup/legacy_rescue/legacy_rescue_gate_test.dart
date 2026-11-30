import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/testing.dart';

import 'fakes.dart';

void main() {
  test('a successful read alone never opens a wallet', () async {
    final cubit = buildLegacyRescueCubit();
    addTearDown(cubit.close);
    await cubit.start();

    // Reading both secrets returns handles but mounts no viewer. The
    // attestation covers what was displayed, not what was fetched.
    final _ = await cubit.readWalletSecret(const LegacyRescueWalletRef('w1'));
    final _ = await cubit.readWalletSecret(const LegacyRescueWalletRef('w2'));

    expect(cubit.state.allExpectedWalletsOpened, isFalse);
    expect(cubit.state.attestationAvailable, isFalse);

    // The rendered viewer completes each opening.
    cubit.markWalletOpened('w1');
    cubit.markWalletOpened('w2');

    expect(cubit.state.allExpectedWalletsOpened, isTrue);
    expect(cubit.state.attestationAvailable, isTrue);
  });

  test(
    'marking a wallet opened without a successful read does nothing',
    () async {
      final cubit = buildLegacyRescueCubit();
      addTearDown(cubit.close);
      await cubit.start();

      cubit.markWalletOpened('w1');
      expect(cubit.state.walletById('w1')?.isOpened, isFalse);
    },
  );

  test('next steps wait for the attestation, every viewer and the labels', () async {
    final cubit = buildLegacyRescueCubit();
    addTearDown(cubit.close);
    await cubit.start();
    final _ = await cubit.readWalletSecret(const LegacyRescueWalletRef('w1'));
    final _ = await cubit.readWalletSecret(const LegacyRescueWalletRef('w2'));
    cubit.markWalletOpened('w1');
    cubit.markWalletOpened('w2');

    expect(cubit.state.labelCount, 3);
    expect(cubit.state.nextStepsUnlocked, isFalse);

    cubit.setAttested(true);
    expect(cubit.state.nextStepsUnlocked, isFalse, reason: 'labels unresolved');

    // Saving alone is never proof.
    await cubit.saveLabels();
    expect(cubit.state.labelsSaved, isTrue);
    expect(cubit.state.nextStepsUnlocked, isFalse);

    // A wrong reselected file stays retryable and never erases the attestation.
    final verify = FakeLabelsVerifyPort(
      verify: Future.value(const Err(LegacyRescueLabelsWrongFileFailure())),
    );
    final failing = buildLegacyRescueCubit(labelsVerify: verify);
    addTearDown(failing.close);
    await failing.start();
    final _ = await failing.readWalletSecret(const LegacyRescueWalletRef('w1'));
    final _ = await failing.readWalletSecret(const LegacyRescueWalletRef('w2'));
    failing.markWalletOpened('w1');
    failing.markWalletOpened('w2');
    failing.setAttested(true);
    await failing.saveLabels();
    await failing.verifyLabels();
    expect(failing.state.attested, isTrue);
    expect(failing.state.nextStepsUnlocked, isFalse);

    await cubit.verifyLabels();
    expect(cubit.state.labelsVerified, isTrue);
    expect(cubit.state.nextStepsUnlocked, isTrue);
  });
}
