import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';

/// The package's custody invariants, as assertions rather than prose.
///
/// Auditing this package should not mean reading it. These tests read `lib/` and check what a reviewer would otherwise have to establish by hand; the frozen on-disk format is pinned by `secret_model_golden_test.dart`.
///
/// They are tripwires, not proofs: they read source text, so a sufficiently creative violation slips past. What they catch is the ordinary way these break — someone adding an operation, a failure or an export without noticing what it costs.
List<ImportDirective> _forbiddenDomainBip39Imports(String source) {
  final forbidden = <ImportDirective>[];
  for (final directive in parseString(
    content: source,
  ).unit.directives.whereType<ImportDirective>()) {
    final uri = directive.uri.stringValue;
    if (uri == null || !uri.startsWith('package:bip39_mnemonic/')) continue;
    final shown = directive.combinators.singleOrNull;
    final languageOnly =
        uri == 'package:bip39_mnemonic/bip39_mnemonic.dart' &&
        directive.prefix == null &&
        directive.configurations.isEmpty &&
        shown is ShowCombinator &&
        shown.shownNames.length == 1 &&
        shown.shownNames.single.name == 'Language';
    if (!languageOnly) forbidden.add(directive);
  }
  return forbidden;
}

final class _FailureConstructions extends RecursiveAstVisitor<void> {
  final Set<String> failures;
  final names = <String>{};

  _FailureConstructions(this.failures);

  void _record(String name) {
    if (failures.contains(name)) names.add(name);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _record(node.constructorName.type.name.lexeme);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Before resolution, an implicit constructor call is a method invocation.
    if (node.target == null) _record(node.methodName.name);
    super.visitMethodInvocation(node);
  }
}

void main() {
  final lib = Directory('lib');
  final sources = lib
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
  String read(String path) => File(path).readAsStringSync();

  /// `lib/src/<module>/…` → the module; `lib/secrets.dart` → null. The
  /// package barrel belongs to no module, so every `src/` import it makes
  /// must be a module entry point.
  String? moduleOf(File file) {
    final parts = file.path.split('/');
    return parts.length >= 4 && parts[1] == 'src' ? parts[2] : null;
  }

  /// Strips `///` and `//` so a name mentioned in prose is not a hit.
  String code(String source) => source
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');

  test('every SecretFailure is constructed in the data layer', () {
    // The boundary carries the two rules that matter — a sealed keystore is never an absence, and no foreign message travels — so a failure built anywhere else bypasses both. `public/` in particular constructs none: it forwards `Result`s (AGENTS.md, rule 11).
    final failures = RegExp(r'final class (\w+Failure) extends SecretFailure')
        .allMatches(read('lib/src/domain/failures.dart'))
        .map((m) => m.group(1)!)
        .toSet();
    expect(failures, isNotEmpty, reason: 'no failures found to check');

    const allowed = {
      'lib/src/domain/failures.dart', // declarations
      'lib/src/data/boundary.dart', // exception → failure, the one try/catch
      'lib/src/data/secret_repository.dart', // the two that are not exceptions: not-found, mnemonic required
      'lib/src/data/database_key_repository.dart', // not-found on an open-only read
      'lib/src/data/backup_guard.dart', // typed outcomes from backup proof reads
      'lib/src/data/view_administration_repository.dart', // typed refusals read from the memberships
    };

    // Absence, unreadable records and duplicate identities are Results from
    // successful inventory queries or claims, not translated exceptions.
    const inventoryResults = {
      'UnsupportedNetworkFailure',
      'UnreadableWalletFailure',
      'WalletRegistrationNotFoundFailure',
      'WalletAlreadyRegisteredFailure',
      'SecretOwnedByAnotherViewFailure',
      'SharedWithOtherViewFailure',
      'ViewsUnsupportedFailure',
    };
    final offenders = <String>[];
    for (final file in sources) {
      if (allowed.contains(file.path)) continue;
      final constructions = _FailureConstructions(failures);
      parseString(content: file.readAsStringSync()).unit.accept(constructions);
      for (final failure in constructions.names) {
        if (file.path == 'lib/src/data/inventory_repository.dart' &&
            inventoryResults.contains(failure)) {
          continue;
        }
        offenders.add('${file.path}: $failure(');
      }
    }
    expect(offenders, isEmpty);
  });

  test('the grouped public surface only forwards to internal operations', () {
    // Grouped calls reuse the inventoried implementation without adding behavior or exposing internal material.
    final body = code(read('lib/src/public/extensions.dart'));

    for (final forbidden in [
      'await ', 'async', 'guard(', 'log.',
      '_repository', '_deriver', '_signer',
      'return ', // every member is a single arrow expression
    ]) {
      expect(
        body.contains(forbidden),
        isFalse,
        reason: 'extensions.dart must not contain "$forbidden"',
      );
    }

    expect(
      RegExp(r'\b(?:SecretMaterial|Mnemonic|Seed)\b').hasMatch(body),
      isFalse,
      reason: 'extensions.dart must not name internal key material',
    );

    // Every member forwards to the representation object and nothing
    // else: as many `_secret.` as there are member bodies.
    final arrows = '=>'.allMatches(body).length;
    final forwards =
        '_secret'.allMatches(body).length + '(this)'.allMatches(body).length;
    expect(forwards, greaterThanOrEqualTo(arrows));
  });

  test('cross-module imports go through the module entry point', () {
    // Dart has no directory-level visibility, so this is what makes
    // "one file per module fronts the others" a rule rather than a
    // habit: `public/` may import `crypto/crypto.dart`; if it reaches for
    // `crypto/signers/bitcoin_signer.dart`, this fails. Inside a module,
    // files import each other freely — that is the implementation.
    const modules = {
      'public',
      'crypto',
      'data',
      'domain',
      'widgets',
      'testing',
    };
    final offenders = <String>[];
    for (final file in sources) {
      final mine = moduleOf(file);
      for (final m in RegExp(
        r"import 'package:secrets/src/([^']+)'",
      ).allMatches(code(file.readAsStringSync()))) {
        final path = m.group(1)!;
        final target = path.split('/').first;
        if (target == mine || !modules.contains(target)) continue;
        // The one upward import: a sealed widget wraps the handle it draws
        // for, and `public/` has no entry point — it is the top.
        if (mine == 'widgets' &&
            {'public/secret.dart', 'public/extensions.dart'}.contains(path)) {
          continue;
        }
        // The rescue's test seam opens the production capability itself, so a
        // fake transport runs the real admission and failure mapping.
        if (mine == 'testing' && path == 'public/legacy_rescue.dart') {
          continue;
        }
        if (path != '$target/$target.dart') {
          offenders.add('${file.path} → $path');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test(
    'each bip39 import is checked even beside an allowed Language import',
    () {
      const mixed = """
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language;
import 'package:bip39_mnemonic/bip39_mnemonic.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' show Language, Mnemonic;
import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
""";
      expect(_forbiddenDomainBip39Imports(mixed), hasLength(3));
      expect(
        _forbiddenDomainBip39Imports("""
import 'package:bip39_mnemonic/bip39_mnemonic.dart'
    show
        Language;
"""),
        isEmpty,
      );
    },
  );

  test('foreign dependencies are confined to the module that owns them', () {
    // Where the FFI is, is the first thing a reviewer of a custody
    // package asks. `crypto/` owns bdk, lwk, boltz and recoverbull;
    // `data/` owns the keystore; `domain/` owns nothing foreign — it is
    // the part that needs no device to be verified; `public/` orchestrates
    // and computes nothing.
    const owner = {
      'rust_bindings': {'crypto'},
      'recoverbull': {'crypto'},
      // `testing/` is a keystore too — the in-memory one the tests install.
      'flutter_secure_storage': {'data', 'testing'},
      // Flutter itself: the sealed widgets, and `PlatformException` — the
      // keystore plugin's error type, on both sides of the seam. `public/`,
      // `crypto/` and `domain/` stay plain Dart.
      'flutter': {'widgets', 'data', 'testing'},
    };
    // The language enum is the same pure-Dart vocabulary used by preview and BIP85.
    const domainMayImport = {
      'primitives',
      'meta',
      'convert',
      'secrets',
      'bip39_mnemonic',
    };

    final offenders = <String>[];
    for (final file in sources) {
      final mine = moduleOf(file);
      if (mine == 'domain') {
        for (final directive in _forbiddenDomainBip39Imports(
          file.readAsStringSync(),
        )) {
          offenders.add(
            '${file.path}: domain may import only the Language enum: ${directive.toSource()}',
          );
        }
      }
      final imports = RegExp(r"import 'package:([a-z_0-9]+)")
          .allMatches(code(file.readAsStringSync()))
          .map((m) => m.group(1)!);
      for (final dep in imports) {
        // Prefix match: `flutter_secure_storage_darwin` and its four federated
        // siblings are the keystore too, and belong where it does.
        // Longest key wins: `flutter_secure_storage_darwin` is the keystore, not Flutter.
        final allowed =
            (owner.entries
                    .where((o) => dep == o.key || dep.startsWith('${o.key}_'))
                    .toList()
                  ..sort((a, b) => b.key.length.compareTo(a.key.length)))
                .map((o) => o.value)
                .firstOrNull;
        if (allowed != null && !allowed.contains(mine)) {
          offenders.add(
            '${file.path} imports $dep (belongs to ${allowed.join('/, ')}/)',
          );
        }
        if (mine == 'domain' && !domainMayImport.contains(dep)) {
          offenders.add('${file.path} imports $dep (domain/ must stay pure)');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('the testing library never reaches production code', () {
    // `package:secrets/testing.dart` installs an in-memory keystore
    // process-wide. It is a second public library, outside `src/`, so
    // `implementation_imports` does not cover it — this does. Only the
    // seam's own files may name it; nothing under `secrets.dart` may.
    final offenders = <String>[];
    for (final file in sources) {
      if (moduleOf(file) == 'testing' || file.path == 'lib/testing.dart') {
        continue;
      }
      final source = code(read(file.path));
      if (RegExp(
        r"(import|export) 'package:secrets/(testing\.dart|src/testing/)",
      ).hasMatch(source)) {
        offenders.add(file.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('the public surface is exactly what is declared here', () {
    // The barrel `show`s some files and re-exports others whole, so a name can become public two levels down. This walks the export graph and compares it to a literal list: adding an export is a diff in this test, with its reason in review.
    Set<String> surfaceOf(String path) {
      final source = code(File(path).readAsStringSync());
      final names = <String>{};

      final declaration = RegExp(
        r'\n(?:final |base |sealed |abstract |interface |mixin )*'
        r'(?:class|enum|extension type|typedef|mixin)\s+(\w+)',
      );
      for (final m in declaration.allMatches(source)) {
        if (!m.group(1)!.startsWith('_')) names.add(m.group(1)!);
      }

      final export = RegExp("export\\s+'([^']+)'(?:\\s+show\\s+([^;]+))?;");
      for (final m in export.allMatches(source)) {
        final shown = m.group(2);
        if (shown != null) {
          names.addAll(
            shown.split(',').map((n) => n.trim()).where((n) => n.isNotEmpty),
          );
          continue;
        }
        names.addAll(
          surfaceOf('lib/${m.group(1)!.replaceFirst('package:secrets/', '')}'),
        );
      }
      return names;
    }

    // Every name a consumer can write after `import 'package:secrets/secrets.dart'`.
    const declared = {
      // lifecycle and handle
      'Secrets', 'Secret', 'SecretEntry', 'UnreadableSecret', 'RestoredVault',
      // scoped inventory reads expose wallet metadata, not descriptors
      'WalletInventory',
      'WalletRegistration',
      'WalletSelection',
      'WalletSigner',
      // exhaustive custody references supplied by seed owners
      'SeedReferencePort', 'SeedReferencesUnavailable',
      // host exclusion between publishing obligations and deleting a parent
      'ParentCustodyAdmissionPort', 'ParentCustodyState', 'ParentCustodyLease',
      'ParentCustodyFailure', 'ParentCustodyBusyFailure',
      'ParentCustodyStorageFailure', 'ParentCustodyStateFailure',
      'ParentCustodyMetadataFailure', 'ParentCustodySeedUnavailableFailure',
      'ParentCustodyReferencedFailure', 'ParentCustodyInventoryFailure',
      'ParentCustodyDeletionFailure',
      'ParentCustodyBackupRequiredFailure',
      'ParentCustodyBackupUnavailableFailure',
      // the grouped spelling: forwards, holds nothing
      'SecretExtension', 'SecretDerivation', 'SecretDescriptors', 'SecretBip85',
      'SecretSigning', 'SecretBackup', 'SecretVerification',
      'SecretSilentPayments', 'DatabaseKeys',
      'Recoverbull', 'SecretPreview',
      'SilentPaymentKeychain',
      'SwapKeychain',
      // sealed display: the only way words reach a screen, built via `secret.widgets`
      'MnemonicView', 'MnemonicChallenge', 'MnemonicTile', 'SecretWidgets',
      // what generate takes: a closed set, never an int
      'MnemonicLength',
      // the BIP39 wordlist a mnemonic is written in, so consumers need not import bip39
      'Language',
      // what operations hand back
      'Descriptors',
      'SwapMasterKey',
      'EncryptedVault',
      'VaultKey',
      'DatabaseKey',
      'SecretInfo',
      'SecretKind',
      // database open results
      'DatabaseOpenFailure',
      'DatabaseKeyProblem',
      'DatabaseKeyUnavailable',
      'DatabaseFileProblem',
      'DatabaseFileUnavailable',
      'DatabaseCipherUnavailable',
      'DatabaseNotReady',
      'DatabaseViewsUnsupported',
      // terminal legacy rescue (FSS9): admission, authorization and handles
      'LegacyRescue', 'LegacyRescueAdmission', 'LegacyRescueNotApplicable',
      'LegacyRescueNotApplicableReason', 'LegacyRescueBlocked',
      'LegacyRescueBlockedReason', 'LegacyRescueReady', 'LegacyRescueState',
      'LegacyRescueFailure', 'LegacyStoreUnavailableFailure',
      'LegacyStoreProblem', 'LegacySeedUnreadableFailure',
      'LegacyPinRejectedFailure', 'LegacyPinLockedFailure',
      'LegacyRescueThrottleUnavailableFailure',
      'LegacyRescueNotAuthorizedFailure', 'LegacyRescueUnavailableFailure',
      'LegacyRescueInUseFailure', 'LegacyRescueCancellation',
      'LegacySeed', 'LegacySeedKind', 'LegacySeedView',
      'LegacySeedEntry', 'UnreadableLegacySeed',
      'LegacyRescueProbe', 'LegacyRescuePresence',
      // views
      'ViewId',
      'ViewSummary',
      'ViewNotOpenFailure',
      'ViewInUseFailure',
      'ViewHoldsSecretsFailure',
      'LastViewFailure',
      'InvalidViewNameFailure',
      'ViewsUnsupportedFailure',
      'SharedWithOtherViewFailure',
      // the failure family
      'SecretFailure',
      'BackupRequiredFailure',
      'BackupStateUnavailableFailure',
      'BackupVerifierUnboundFailure',
      'SecretAlreadyExistsFailure',
      'SecretOwnedByAnotherViewFailure',
      'SecretNotFoundFailure',
      'FetchSecretFailure',
      'StoreSecretFailure', 'TrashSecretFailure', 'KeystoreLockedFailure',
      'DatabaseKeyCorruptFailure', 'MnemonicRequiredFailure',
      'InvalidMnemonicFailure',
      'InvalidVaultFailure',
      'VaultIdentityMismatchFailure',
      'UnsupportedNetworkFailure', 'FingerprintMismatchFailure',
      'UseSecretFailure',
      'UnreadableWalletFailure', 'WalletRegistrationNotFoundFailure',
      'WalletAlreadyRegisteredFailure',
    };

    expect(surfaceOf('lib/secrets.dart'), declared);
  });

  test('the stored mnemonic has no exit: revealMnemonic is @internal', () {
    // The README promises it; removing the annotation would otherwise pass
    // green. `@internal` is what turns a feature reaching for the words
    // into an analyzer error, so it is the seal, not the documentation of one.
    final body = code(read('lib/src/public/secret.dart'));
    expect(
      RegExp(
        r'@internal\s+(?:@useResult\s+)?Future<Result<RevealedMnemonic, SecretFailure>>\s+revealMnemonic\(',
      ).hasMatch(body),
      isTrue,
      reason: 'revealMnemonic must be annotated @internal',
    );
    expect(
      code(read('lib/src/public/extensions.dart')),
      isNot(contains('revealMnemonic')),
      reason: 'the sugar must not re-export the exit',
    );
  });

  test('the sealed widgets hand out widgets, never a word', () {
    // A1 (Codex, 2026-09-16): a builder that receives `String word` lets a
    // `Map<int, String>` in the callback rebuild the mnemonic — no import of
    // internals needed. So the host gets a `PaintedWord`, whose text has no
    // accessor, and this holds the signatures to it.
    final view = code(read('lib/src/widgets/mnemonic_view.dart'));
    final challenge = code(read('lib/src/widgets/mnemonic_challenge.dart'));
    final sealed = code(read('lib/src/widgets/painted_text.dart'));

    expect(
      RegExp(r'Function\(BuildContext context, int number, Widget word\)')
          .hasMatch(view),
      isTrue,
      reason: 'wordBuilder must receive the word as a widget',
    );
    expect(view, isNot(contains('String word')));
    expect(
      RegExp(r'final Widget word;').hasMatch(challenge),
      isTrue,
      reason: 'MnemonicTile.word must be a widget',
    );
    expect(challenge, isNot(contains('final String word')));
    // And the widget itself exposes nothing: private fields, no getter.
    expect(sealed, contains('final List<String> _cells;'));
    expect(sealed, contains('final String _plain;'));
    expect(
      RegExp(r'final (String|List<String>) [a-zA-Z]').hasMatch(sealed),
      isFalse,
      reason: 'no public field may hold the text',
    );
    expect(RegExp(r'String get \w+').hasMatch(sealed), isFalse);
    // Not part of the surface — it is the seal, not an API.
    expect(read('lib/secrets.dart'), isNot(contains('painted_text')));
  });

  test('every operation on Secret is inventoried', () {
    // `Secret` is the audit surface: nothing appears on it unlisted. The verdict matters more than the return type — `bip85Hex` hands back entropy in a `String`, which a type-name filter misses.
    const inventory = {
      // derived: public keys, descriptors, signatures, a verdict
      'xpub': 'derived',
      'bitcoinDescriptors': 'derived',
      'liquidDescriptor': 'derived',
      'signPsbt': 'derived',
      'signPset': 'derived',
      'verifyWords': 'derived',
      'verifyPassphrase': 'derived',
      'verifySeed': 'derived',
      // material by design: children this feature was asked to create, for use elsewhere
      'bip85Hex': 'material',
      'bip85Mnemonic': 'material',
      'swapKey': 'material',
      // material: the stored secret itself, and `@internal` — only the
      // package's own sealed widgets may call it
      'revealMnemonic': 'material',
      // a bwk account that scans and signs; bwk holds signing capability while it lives
      'silentPaymentsAccount': 'capability',
      // ciphertext plus the key that opens it
      'backupRecoverbull': 'ciphertext',
    };

    // Every public member of `Secret`, whatever it returns. M2 (Codex,
    // 2026-09-16): matching `Future<Result<…>>` alone let a
    // `Future<String> exportMnemonic()` through all seven invariants. So
    // this reads each declaration at class-body indentation and keeps the
    // ones that are not the constructor, the handle's two values, or
    // `toString`; anything else must be inventoried with a verdict.
    // Read as Dart, not as text. Two regexes in a row let a
    // `Future<String>` and then a `dynamic exportMnemonic()` through
    // (Codex, M2/M3, 2026-09-16/17); the AST has no such blind spot. Every
    // member of `Secret` that is not the constructor, the handle's two values
    // or `toString` is an operation: inventoried, with a verdict, returning
    // `Future<Result<…, SecretFailure>>`.
    final unit = parseString(
      content: File('lib/src/public/secret.dart').readAsStringSync(),
      path: 'lib/src/public/secret.dart',
    ).unit;
    final secretClass = unit.declarations
        .whereType<ClassDeclaration>()
        .singleWhere((c) => c.namePart.typeName.lexeme == 'Secret');
    final members = switch (secretClass.body) {
      BlockClassBody(:final members) => members,
      EmptyClassBody() => const <ClassMember>[],
    };

    final operations = <String, String>{};
    final others = <String>[];
    for (final member in members) {
      switch (member) {
        case ConstructorDeclaration():
          continue;
        case FieldDeclaration(:final fields):
          for (final v in fields.variables) {
            final field = v.name.lexeme;
            if (field.startsWith('_') || field == 'info') continue;
            others.add('field $field');
          }
        case MethodDeclaration(:final name, :final returnType, :final isGetter):
          if (name.lexeme.startsWith('_')) continue;
          if (isGetter) {
            if (name.lexeme != 'id') others.add('getter ${name.lexeme}');
            continue;
          }
          if (name.lexeme == 'toString') continue;
          expect(
            member.metadata.any(
              (annotation) => annotation.name.toSource() == 'internal',
            ),
            isTrue,
            reason:
                'Secret.${name.lexeme} is implemented here but exposed only through a grouped operation',
          );
          operations[name.lexeme] = returnType?.toSource() ?? 'dynamic';
        default:
          others.add(member.toSource().split('\n').first);
      }
    }

    expect(
      others,
      isEmpty,
      reason: 'Secret exposes only `info`, `id`, `toString` and its operations',
    );
    expect(
      operations.keys.toSet(),
      inventory.keys.toSet(),
      reason: 'every public member of Secret is an operation and belongs in the inventory above, with its verdict — whatever it returns',
    );
    for (final MapEntry(key: name, value: type) in operations.entries) {
      expect(
        type,
        startsWith('Future<Result<'),
        reason:
            'Secret.$name returns $type — every operation returns Future<Result<…, SecretFailure>>, the one type a caller handles',
      );
    }

    expect(
      inventory.entries.where((e) => e.value == 'material').map((e) => e.key),
      unorderedEquals([
        'bip85Hex',
        'bip85Mnemonic',
        'swapKey',
        'revealMnemonic',
      ]),
      reason: 'the four that hand back key material; README must match',
    );
  });
  test('a legacy seed handle has no material accessor', () {
    // The handle names one wallet; its words and bytes reach a screen only
    // through LegacySeedView. A getter here would hand them to any host code.
    final unit = parseString(content: read('lib/src/domain/legacy_seed.dart'))
        .unit;
    final seed = unit.declarations.whereType<ClassDeclaration>().singleWhere(
      (declaration) => declaration.namePart.typeName.lexeme == 'LegacySeed',
    );
    final members = switch (seed.body) {
      BlockClassBody(:final members) => members,
      EmptyClassBody() => const <ClassMember>[],
    };

    final exposed = <String>[];
    for (final member in members) {
      switch (member) {
        case FieldDeclaration(:final fields):
          for (final variable in fields.variables) {
            final name = variable.name.lexeme;
            if (!name.startsWith('_')) exposed.add(name);
          }
        case MethodDeclaration(:final name) when !name.lexeme.startsWith('_'):
          exposed.add(name.lexeme);
        case ConstructorDeclaration():
          break;
        default:
          break;
      }
    }

    expect(
      exposed,
      unorderedEquals(['kind', 'isCurrent']),
      reason:
          'LegacySeed exposes identity and currency only, never its material',
    );
  });
}
