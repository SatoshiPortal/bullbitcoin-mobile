import 'package:flutter_test/flutter_test.dart';

/// Every `package:secrets` import the headless background composition may
/// contain, matched exactly so a different entry point, an extra `show` name or
/// a second import of the same library still fails the guard.
///
/// `SecretsImport` is the split-v1 participant: the only thing this composition
/// still asks of the custody package. Reading the previous install's FSS9
/// phrases belongs to `features/legacy_rescue`.
const _bootstrapSecretsImports = [
  "import 'package:secrets/migration.dart' show SecretsImport;",
];

const _walletSetupSecretsImports = [
  "import 'package:secrets/storage.dart' show BackgroundWalletDescriptors;",
];

void expectOnlyBackgroundWalletStorage({
  required String bootstrap,
  required String walletSetup,
}) {
  for (final (source, allowedImports) in [
    (bootstrap, _bootstrapSecretsImports),
    (walletSetup, _walletSetupSecretsImports),
  ]) {
    var remaining = source;
    for (final allowedImport in allowedImports) {
      expect(source, contains(allowedImport));
      remaining = remaining.replaceFirst(allowedImport, '');
    }
    expect(remaining, isNot(contains('package:secrets')));
    expect(
      source,
      isNot(
        matches(
          RegExp(
            r'\b(?:ExclusiveAdmission|PreparedOwner|prepare|importLegacy|initializeFresh)\b',
          ),
        ),
      ),
    );
  }
  expect(
    bootstrap,
    matches(
      RegExp(r'if \(task == BackgroundTask\.walletsSync\)\s*SecretsImport\('),
    ),
  );
  expect(bootstrap, contains('await cutover.admit()'));
  // The feature's probe is the default classification and it runs before
  // admission, so a deferred store never reaches a platform path, database or
  // secret.
  const defaultProbe = 'mustDefer ?? LegacyRescueProbe.backgroundMustDefer';
  expect(bootstrap, contains(defaultProbe));
  expect(
    bootstrap.indexOf(defaultProbe),
    lessThan(bootstrap.indexOf('cutover.admit()')),
  );
  expect(walletSetup, contains('await BackgroundWalletDescriptors.open('));
}
