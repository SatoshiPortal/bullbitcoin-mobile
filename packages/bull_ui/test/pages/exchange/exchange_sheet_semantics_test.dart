import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _noop() {}

void main() {
  const deletionTitle = 'Account Deletion Requested';
  const confirmationTitle = 'Delete Account';

  for (final (title, sheet) in [
    (deletionTitle, const ExchangeDeletionRequestedSheet(onClose: _noop)),
    (
      confirmationTitle,
      const ExchangeAccountDeletionSheet(onCancel: _noop, onConfirm: _noop),
    ),
  ]) {
    testWidgets('$title names its sheet route as a heading', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: bullUiLocalizationsDelegates,
            theme: AppTheme.themeData(AppThemeType.light),
            home: Scaffold(body: sheet),
          ),
        );
        final heading = find.ancestor(
          of: find.text(title),
          matching: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.header == true,
          ),
        );
        expect(heading, findsOneWidget);
        expect(tester.widget<Semantics>(heading).properties.namesRoute, isTrue);
      } finally {
        semantics.dispose();
      }
    });
  }
}
