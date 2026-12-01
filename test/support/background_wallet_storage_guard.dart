import 'package:flutter_test/flutter_test.dart';

/// Every `package:secrets` import the headless background composition may
/// contain, matched exactly so a different entry point, an extra `show` name or
/// a second import of the same library still fails the guard.
///
/// `SecretsImport` is the split-v1 participant. The probe trio only reads the
/// native storage classification; the package README keeps it to a read-only
/// inspection, with no PIN, seed, grant, attempt budget, database or path.
const _bootstrapSecretsImports = [
  "import 'package:secrets/migration.dart' show SecretsImport;",
  "import 'package:secrets/secrets.dart'\n"
      '    show LegacyRescueFailure, LegacyRescuePresence, LegacyRescueProbe;',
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
  // The probe is the default classification and it runs before admission, so a
  // non-normal store never reaches a platform path, database or secret.
  const defaultProbe = 'inspect ?? LegacyRescueProbe.inspect';
  expect(bootstrap, contains(defaultProbe));
  expect(
    bootstrap.indexOf(defaultProbe),
    lessThan(bootstrap.indexOf('cutover.admit()')),
  );
  expect(walletSetup, contains('await BackgroundWalletDescriptors.open('));
}
