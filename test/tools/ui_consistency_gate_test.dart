import 'dart:io';

import 'package:test/test.dart';

import '../../tools/ui_consistency_gate.dart';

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

  test('detects all five consistency rules while honoring allowlists', () {
    _write(tempRoot, 'features/sample/lib/bad.dart', '''
import 'package:bull_ui/src/internal.dart';
import 'package:bull_ui/app_theme.dart';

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
    expect(counts[('app-colors-access', 'features/sample/lib/bad.dart')], 2);
    expect(counts[('raw-overlay', 'features/sample/lib/bad.dart')], 2);
    expect(counts[('legacy-bull-button', 'features/sample/lib/bad.dart')], 2);
    expect(counts[('raw-text-form-field', 'features/sample/lib/bad.dart')], 1);
    expect(counts.length, 5);
  });

  test('enforces strict ratchet on baseline (exact pass, exceed, stale)', () {
    _write(
      tempRoot,
      'features/sample/lib/a.dart',
      'void f() { TextFormField(); }\n',
    );
    _write(
      tempRoot,
      'tools/ui_consistency_baseline.tsv',
      'raw-text-form-field\tfeatures/sample/lib/a.dart\t1\n',
    );
    _write(tempRoot, 'tools/ui_consistency_fm_deferrals.tsv', '');

    expect(checkUiConsistency(tempRoot.path).errors, isEmpty);

    _write(
      tempRoot,
      'features/sample/lib/a.dart',
      'void f() { TextFormField(); TextFormField(); }\n',
    );
    expect(
      checkUiConsistency(tempRoot.path).errors,
      contains(startsWith('new-violation:')),
    );

    _write(tempRoot, 'features/sample/lib/a.dart', 'void f() {}\n');
    expect(
      checkUiConsistency(tempRoot.path).errors,
      contains(startsWith('stale-baseline:')),
    );
  });

  test(
    'treats fm_deferrals as ceiling-only (drops stay green, raises fail)',
    () {
      _write(
        tempRoot,
        'features/fm/lib/a.dart',
        'void f() { TextFormField(); }\n',
      );
      _write(tempRoot, 'tools/ui_consistency_baseline.tsv', '');
      _write(
        tempRoot,
        'tools/ui_consistency_fm_deferrals.tsv',
        'raw-text-form-field\tfeatures/fm/lib/a.dart\t2\n',
      );

      expect(checkUiConsistency(tempRoot.path).errors, isEmpty);

      _write(tempRoot, 'features/fm/lib/a.dart', 'void f() {}\n');
      expect(checkUiConsistency(tempRoot.path).errors, isEmpty);

      _write(
        tempRoot,
        'features/fm/lib/a.dart',
        'void f() { TextFormField(); TextFormField(); TextFormField(); }\n',
      );
      expect(
        checkUiConsistency(tempRoot.path).errors,
        contains(startsWith('fm-deferral-exceeded:')),
      );
    },
  );
}
