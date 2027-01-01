import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required DateTime? start,
    required DateTime? end,
    required void Function(DateTime? start, DateTime? end) onChanged,
    bool loading = false,
    Locale locale = const Locale('en'),
  }) => tester.pumpWidget(
    MaterialApp(
      theme: testBullThemeData(Brightness.light),
      locale: locale,
      supportedLocales: [locale],
      localizationsDelegates: const [
        TransactionsLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      home: Scaffold(
        body: ExportTransactionsSheet(
          start: start,
          end: end,
          loading: loading,
          onChanged: onChanged,
          onExport: () {},
        ),
      ),
    ),
  );

  testWidgets('words itself and shows any date for an open range', (
    tester,
  ) async {
    await pump(tester, start: null, end: null, onChanged: (_, _) {});
    expect(find.text('Transaction History'), findsOneWidget);
    expect(find.text('START DATE'), findsOneWidget);
    expect(find.text('END DATE'), findsOneWidget);
    expect(find.text('Any'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Export CSV'), findsOneWidget);
  });

  testWidgets('words itself in the selected locale', (tester) async {
    await pump(
      tester,
      start: null,
      end: null,
      onChanged: (_, _) {},
      locale: const Locale('it'),
    );
    expect(find.text('Cronologia transazioni'), findsOneWidget);
    expect(find.text('DATA INIZIO'), findsOneWidget);
    expect(find.text('Qualsiasi'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Esporta CSV'), findsOneWidget);
  });

  testWidgets('a picked start date is reported with the current end date', (
    tester,
  ) async {
    final end = DateTime(2024, 6, 30);
    final changes = <(DateTime?, DateTime?)>[];
    await pump(
      tester,
      start: null,
      end: end,
      onChanged: (start, end) => changes.add((start, end)),
    );
    await tester.tap(find.bySemanticsLabel('Start date'));
    await tester.pumpAndSettle();
    expect(find.text('Start date'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(changes, hasLength(1));
    final (pickedStart, pickedEnd) = changes.single;
    expect(pickedStart, isNotNull);
    expect(pickedEnd, end);
  });

  testWidgets('clearing a date reports it as open and keeps the other', (
    tester,
  ) async {
    final start = DateTime(2024, 1, 15);
    final end = DateTime(2024, 6, 30);
    final changes = <(DateTime?, DateTime?)>[];
    await pump(
      tester,
      start: start,
      end: end,
      onChanged: (start, end) => changes.add((start, end)),
    );
    final clear = find.byTooltip(
      MaterialLocalizations.of(
        tester.element(find.byType(ExportTransactionsSheet)),
      ).clearButtonTooltip,
    );
    expect(clear, findsNWidgets(2));
    await tester.tap(clear.first);
    await tester.pump();
    expect(changes.single, (null, end));
  });

  testWidgets('export is disabled while loading', (tester) async {
    await pump(
      tester,
      start: null,
      end: null,
      onChanged: (_, _) {},
      loading: true,
    );
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Export CSV')),
      isSemantics(label: 'Export CSV', isButton: true, isEnabled: false),
    );
    semantics.dispose();
  });
}
