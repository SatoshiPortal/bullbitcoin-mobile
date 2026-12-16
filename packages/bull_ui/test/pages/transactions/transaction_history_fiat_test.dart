import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  Widget buildRow({BullAmountScope? Function(Widget child)? wrap}) {
    final row = TransactionHistoryRow(
      TransactionHistoryRowData(
        key: const ValueKey('row'),
        direction: TransactionHistoryDirection.exchange,
        amountLabel: '250.00 CAD',
        networkLabel: 'Funding',
        networkColor: const Color(0xFFCCCCCC),
        status: const TransactionHistoryStatusData(
          'Today',
          icon: Icons.check_circle_outline,
        ),
        onTap: () {},
      ),
    );
    return MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: const [bullUiLocalizationsDelegate],
      home: Scaffold(body: wrap == null ? row : wrap(row)),
    );
  }

  testWidgets(
    'hides fiat amount with currency when BullAmountScope is absent',
    (tester) async {
      await tester.pumpWidget(buildRow());
      expect(find.text('** CAD'), findsOneWidget);
      expect(find.text('250.00 CAD'), findsNothing);
    },
  );

  testWidgets('hides fiat amount with currency when hideAmounts is true', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildRow(
        wrap: (child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: true,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: child,
        ),
      ),
    );
    expect(find.text('** CAD'), findsOneWidget);
    expect(find.text('250.00 CAD'), findsNothing);
  });

  testWidgets('shows fiat amount when hideAmounts is false', (tester) async {
    await tester.pumpWidget(
      buildRow(
        wrap: (child) => BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: child,
        ),
      ),
    );
    expect(find.text('250.00 CAD'), findsOneWidget);
  });
}
