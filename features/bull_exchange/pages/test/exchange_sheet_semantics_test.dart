import 'package:bull_ui/app_theme.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountDeletionSheet, ExchangeDeletionRequestedSheet;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const deletionTitle = 'Account Deletion Requested';
  const confirmationTitle = 'Delete Account';

  for (final (title, sheet) in [
    (
      deletionTitle,
      ExchangeDeletionRequestedSheet(
        title: deletionTitle,
        description: 'The request is pending.',
        closeLabel: 'Close',
        onClose: () {},
      ),
    ),
    (
      confirmationTitle,
      ExchangeAccountDeletionSheet(
        title: confirmationTitle,
        description: 'Confirm your request for account deletion.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Delete',
        onCancel: () {},
        onConfirm: () {},
      ),
    ),
  ]) {
    testWidgets('$title names its sheet route as a heading', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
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
