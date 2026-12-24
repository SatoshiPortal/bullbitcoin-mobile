import 'dart:io';

import 'package:test/test.dart';

import '../../tools/ui_consistency_gate.dart';

// Built dynamically so test/package_import_boundary_test.dart does not mistake
// fixture source strings for real cross-member imports.
const _pkg = 'package:';

void _write(Directory root, String relativePath, String content) {
  final file = File('${root.path}/$relativePath');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

void main() {
  late Directory tempRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('ui_consistency_gate_test_');
  });

  tearDown(() {
    if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
  });

  test('visual members cannot import kit internals or the app theme', () {
    const path = 'features/example/pages/lib/src/page.dart';
    _write(tempRoot, path, '''
import 'package:bull_ui/bull_ui.dart'
  if (dart.library.io) 'package:bull_ui/src/theme/bull_theme.dart';
export 'package:bull_ui/app_theme.dart';
''');
    expect(scanUiConsistency(tempRoot.path), {
      ('app-theme-import', path): 1,
      ('bull-ui-src-import', path): 1,
    });
  });

  test('detects all six consistency rules while honoring allowlists', () {
    _write(tempRoot, 'features/sample/lib/bad.dart', '''
import '${_pkg}bull_ui/src/internal.dart';
import '${_pkg}bull_ui/app_theme.dart';

void f(dynamic context) {
  final c = context.appColors.primary;
  showDialog(context: context, builder: (_) => c);
  ScaffoldMessenger.of(context).showSnackBar(c);
  BullButton.big(label: 'a');
  const BullButton.small(label: 'b');
  TextFormField();
}
''');
    _write(
      tempRoot,
      'packages/bull_ui/lib/src/payments/bull_action_bar_surface.dart',
      '''
import 'package:bull_ui/app_theme.dart';
void f(dynamic context) {
  final _ = context.appColors.background;
}
''',
    );
    _write(
      tempRoot,
      'packages/bull_ui/lib/src/inputs/bull_text_form_field.dart',
      '''
void f() {
  TextFormField();
}
''',
    );
    _write(tempRoot, 'packages/bull_ui/lib/src/buttons/bull_button.dart', '''
void f() {
  BullButton.big();
  const BullButton.small();
}
''');
    _write(tempRoot, 'packages/bull_ui/lib/src/overlays/bull_dialog.dart', '''
void f() {
  showDialog();
}
''');
    _write(
      tempRoot,
      'packages/bull_ui/lib/src/feedback/bull_snack_bar.dart',
      '''
void f(dynamic m) {
  m.showSnackBar();
}
''',
    );

    final counts = scanUiConsistency(tempRoot.path);
    expect(counts[('bull-ui-src-import', 'features/sample/lib/bad.dart')], 1);
    expect(counts[('app-theme-import', 'features/sample/lib/bad.dart')], 1);
    expect(counts[('app-colors-access', 'features/sample/lib/bad.dart')], 1);
    expect(counts[('raw-overlay', 'features/sample/lib/bad.dart')], 2);
    expect(counts[('legacy-bull-button', 'features/sample/lib/bad.dart')], 2);
    expect(counts[('raw-text-form-field', 'features/sample/lib/bad.dart')], 1);
    expect(counts.length, 6);
  });

  test('treats baseline as ceiling (drops print notice, raises fail)', () {
    _write(
      tempRoot,
      'features/sample/lib/a.dart',
      'import \'package:flutter/material.dart\';\nvoid f() { TextFormField(); }\n',
    );
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/a.dart\t1\n',
    );

    expect(checkUiConsistency(tempRoot.path).errors, isEmpty);

    _write(
      tempRoot,
      'features/sample/lib/a.dart',
      'import \'package:flutter/material.dart\';\nvoid f() { TextFormField(); TextFormField(); }\n',
    );
    expect(
      checkUiConsistency(tempRoot.path).errors,
      contains(startsWith('new-violation:')),
    );

    _write(tempRoot, 'features/sample/lib/a.dart', 'void f() {}\n');
    final lowered = checkUiConsistency(tempRoot.path);
    expect(lowered.errors, isEmpty);
    expect(
      lowered.notices,
      contains(
        'lower the baseline: remove raw-text-form-field\tfeatures/sample/lib/a.dart (was 1)',
      ),
    );
  });

  test('resolves relative and conditional imports for bull_ui boundaries', () {
    _write(tempRoot, 'packages/bull_ui/lib/pages/settings/rel_page.dart', '''
import '../../src/theme/bull_theme.dart';
import '../../bull_ui.dart';
import '../../bull_ui.dart' if (dart.library.io) '../../app_theme.dart';
import '${_pkg}bull_ui/pages/../src/theme/bull_theme.dart';
export '${_pkg}bull_ui/bull_ui.dart' if (dart.library.io) '${_pkg}bull_ui/./app_theme.dart';
''');
    final counts = scanUiConsistency(tempRoot.path);
    expect(
      counts[(
        'bull-ui-src-import',
        'packages/bull_ui/lib/pages/settings/rel_page.dart',
      )],
      2,
    );
    expect(
      counts[(
        'app-theme-import',
        'packages/bull_ui/lib/pages/settings/rel_page.dart',
      )],
      2,
    );
  });

  test('honors import prefixes and ignores unrelated homonyms', () {
    _write(tempRoot, 'features/sample/lib/prefixed.dart', '''
import 'package:flutter/material.dart' as m;
import 'package:bull_ui/bull_ui.dart' as ui;

void f(dynamic context, dynamic controller) {
  m.TextFormField();
  ui.BullButton.big(label: 'a');
  const ui.BullButton.small(label: 'b');
  m.showDialog(context: context, builder: (_) => null);
  controller.showDialog();
  controller..showDialog();
}
''');
    _write(tempRoot, 'features/sample/lib/homonyms.dart', '''
class TextFormField {}
class BullButton {
  const BullButton.big();
}
void showDialog() {}

void f() {
  TextFormField();
  const BullButton.big();
  showDialog();
}
''');
    final counts = scanUiConsistency(tempRoot.path);
    expect(
      counts[('raw-text-form-field', 'features/sample/lib/prefixed.dart')],
      1,
    );
    expect(
      counts[('legacy-bull-button', 'features/sample/lib/prefixed.dart')],
      2,
    );
    expect(counts[('raw-overlay', 'features/sample/lib/prefixed.dart')], 1);
    expect(
      counts.keys.where((k) => k.$2 == 'features/sample/lib/homonyms.dart'),
      isEmpty,
    );
  });

  test('counts root lib appColors access while allowing app_theme import', () {
    _write(tempRoot, 'lib/app_shell.dart', '''
import 'package:bull_ui/app_theme.dart';

void f(dynamic context) {
  final _ = context.appColors.primary;
  final __ = AppColors.light;
}
''');
    final counts = scanUiConsistency(tempRoot.path);
    expect(counts[('app-theme-import', 'lib/app_shell.dart')], isNull);
    expect(counts[('app-colors-access', 'lib/app_shell.dart')], 2);
  });

  test('applies directory exclusions only to repo-relative paths', () {
    final nestedRoot = Directory('${tempRoot.path}/build/repo')
      ..createSync(recursive: true);
    _write(
      nestedRoot,
      'features/sample/lib/a.dart',
      'import \'package:flutter/material.dart\';\nvoid f() { TextFormField(); }\n',
    );
    _write(
      nestedRoot,
      'features/sample/lib/build/ignored.dart',
      'import \'package:flutter/material.dart\';\nvoid f() { TextFormField(); }\n',
    );
    final counts = scanUiConsistency(nestedRoot.path);
    expect(counts[('raw-text-form-field', 'features/sample/lib/a.dart')], 1);
    expect(
      counts[('raw-text-form-field', 'features/sample/lib/build/ignored.dart')],
      isNull,
    );
  });

  test('rejects duplicate keys within one TSV with file:row diagnostic', () {
    _write(tempRoot, 'tools/ui_consistency_baseline.tsv', '''
raw-text-form-field\tfeatures/sample/lib/a.dart\t1
raw-text-form-field\tfeatures/sample/lib/a.dart\t2
''');
    expect(
      () => checkUiConsistency(tempRoot.path),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('ui_consistency_baseline.tsv:2'),
            contains('Duplicate'),
          ),
        ),
      ),
    );
  });

  test('CLI exits 64 on --root without a value', () {
    final res = Process.runSync('fvm', [
      'dart',
      'tools/ui_consistency_gate.dart',
      '--root',
    ]);
    expect(res.exitCode, 64);
  });

  test('compare-ref rejects new keys and allowance increases', () {
    void git(List<String> args) {
      final res = Process.runSync('git', ['-C', tempRoot.path, ...args]);
      expect(res.exitCode, 0, reason: 'git $args failed: ${res.stderr}');
    }

    git(['init']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.com']);
    git(['config', 'commit.gpgsign', 'false']);

    _write(
      tempRoot,
      'features/sample/lib/a.dart',
      'import \'package:flutter/material.dart\';\nvoid f() { TextFormField(); }\n',
    );
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/a.dart\t2\n',
    );
    git(['add', '.']);
    git(['commit', '-m', 'base']);

    // Lowering allowance is allowed.
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/a.dart\t1\n',
    );
    expect(
      checkUiConsistency(tempRoot.path, compareRef: 'HEAD').errors,
      isEmpty,
    );

    // Increasing allowance fails even if source matches.
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/a.dart\t3\n',
    );
    expect(
      checkUiConsistency(tempRoot.path, compareRef: 'HEAD').errors,
      contains(startsWith('ratchet-increase:')),
    );

    // Adding a new key fails.
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/a.dart\t2\n'
          'raw-overlay\tfeatures/sample/lib/a.dart\t1\n',
    );
    expect(
      checkUiConsistency(tempRoot.path, compareRef: 'HEAD').errors,
      contains(startsWith('ratchet-new-key:')),
    );
  });

  test(
    'compare-ref skips missing baseline at ref but enforces existing empty TSV',
    () {
      void git(List<String> args) {
        final res = Process.runSync('git', ['-C', tempRoot.path, ...args]);
        expect(res.exitCode, 0, reason: 'git $args failed: ${res.stderr}');
      }

      git(['init']);
      git(['config', 'user.name', 'Test']);
      git(['config', 'user.email', 'test@example.com']);
      git(['config', 'commit.gpgsign', 'false']);

      _write(
        tempRoot,
        'features/sample/lib/a.dart',
        'import \'package:flutter/material.dart\';\nvoid f() { TextFormField(); }\n',
      );
      git(['add', '.']);
      git(['commit', '-m', 'before-gate']);

      // Baseline missing at HEAD (introducing PR): skipped with notice.
      _write(
        tempRoot,
        'tools/ui_consistency_baseline.tsv',
        'raw-text-form-field\tfeatures/sample/lib/a.dart\t1\n',
      );
      final missing = checkUiConsistency(tempRoot.path, compareRef: 'HEAD');
      expect(missing.errors, isEmpty);
      expect(
        missing.notices,
        contains(
          contains('tools/ui_consistency_baseline.tsv does not exist at HEAD'),
        ),
      );

      // Commit an empty baseline TSV at HEAD.
      _write(tempRoot, 'tools/ui_consistency_baseline.tsv', '');
      git(['add', 'tools/ui_consistency_baseline.tsv']);
      git(['commit', '-m', 'empty-baseline']);

      // Adding a key to the existing empty baseline MUST fail.
      _write(
        tempRoot,
        'tools/ui_consistency_baseline.tsv',
        'raw-text-form-field\tfeatures/sample/lib/a.dart\t1\n',
      );
      final emptyBase = checkUiConsistency(tempRoot.path, compareRef: 'HEAD');
      expect(emptyBase.errors, contains(startsWith('ratchet-new-key:')));
    },
  );

  test(
    'rejects non-integer or negative TSV counts with file:row diagnostic',
    () {
      _write(
        tempRoot,
        'tools/ui_consistency_baseline.tsv',
        'raw-text-form-field\tfeatures/sample/lib/a.dart\tnotanumber\n',
      );
      expect(
        () => checkUiConsistency(tempRoot.path),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('ui_consistency_baseline.tsv:1'),
              contains('Invalid count'),
            ),
          ),
        ),
      );

      _write(
        tempRoot,
        'tools/ui_consistency_baseline.tsv',
        'raw-text-form-field\tfeatures/sample/lib/a.dart\t-1\n',
      );
      expect(
        () => checkUiConsistency(tempRoot.path),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('ui_consistency_baseline.tsv:1'),
              contains('Invalid count'),
            ),
          ),
        ),
      );
    },
  );

  test('compare-ref accepts renamed file when old key disappears with count >= new', () {
    void git(List<String> args) {
      final res = Process.runSync('git', ['-C', tempRoot.path, ...args]);
      expect(res.exitCode, 0, reason: 'git $args failed: ${res.stderr}');
    }

    git(['init']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'user.email', 'test@example.com']);
    git(['config', 'commit.gpgsign', 'false']);

    _write(
      tempRoot,
      'features/sample/lib/old_name.dart',
      'import \'package:flutter/material.dart\';\n'
          'void f() { TextFormField(); TextFormField(); }\n',
    );
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/old_name.dart\t2\n',
    );
    git(['add', '.']);
    git(['commit', '-m', 'base']);

    git([
      'mv',
      'features/sample/lib/old_name.dart',
      'features/sample/lib/new_name.dart',
    ]);
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/new_name.dart\t2\n',
    );
    expect(
      checkUiConsistency(tempRoot.path, compareRef: 'HEAD').errors,
      isEmpty,
    );

    // Increasing allowance on a renamed file still fails.
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/new_name.dart\t3\n',
    );
    expect(
      checkUiConsistency(tempRoot.path, compareRef: 'HEAD').errors,
      contains(startsWith('ratchet-increase:')),
    );
  });
}
