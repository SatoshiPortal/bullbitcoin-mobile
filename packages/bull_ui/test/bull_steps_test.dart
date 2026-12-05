import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const _steps = [
  BullStep('Amount', caption: 'Choose how much'),
  BullStep('Review'),
  BullStep('Done'),
];

List<Container> _markers(WidgetTester tester) {
  return tester
      .widgetList<Container>(
        find.descendant(
          of: find.byType(BullSteps),
          matching: find.byType(Container),
        ),
      )
      .where(
        (container) =>
            container.constraints ==
            const BoxConstraints.tightFor(width: 16, height: 16),
      )
      .toList();
}

void main() {
  testWidgets('renders done, current and upcoming markers', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullSteps(
          steps: _steps,
          currentIndex: 1,
          semanticLabel: 'Payment progress',
        ),
      ),
    );
    final colors = tester.element(find.byType(BullSteps)).bull;
    final markers = _markers(tester);
    expect(markers, hasLength(3));

    final done = markers[0].decoration as BoxDecoration;
    expect(done.color, colors.text);
    expect(done.border, isNull);

    final current = markers[1].decoration as BoxDecoration;
    expect(current.color, colors.transparent);
    expect(current.border?.top.color, colors.primary);
    expect(current.border?.top.width, 2);
    final dot = tester.widget<Container>(
      find.descendant(
        of: find.byWidget(markers[1]),
        matching: find.byType(Container),
      ),
    );
    expect((dot.decoration as BoxDecoration).color, colors.primary);

    final upcoming = markers[2].decoration as BoxDecoration;
    expect(upcoming.color, colors.transparent);
    expect(upcoming.border?.top.color, colors.outlineVariant);
    expect(upcoming.border?.top.width, 1);
  });

  testWidgets('marks only the current step as selected', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          const BullSteps(
            steps: _steps,
            currentIndex: 1,
            semanticLabel: 'Payment progress',
          ),
        ),
      );
      expect(find.bySemanticsLabel('Payment progress'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Review')),
        matchesSemantics(
          label: 'Review',
          isSelected: true,
          hasSelectedState: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Amount Choose how much')),
        matchesSemantics(
          label: 'Amount Choose how much',
          isSelected: false,
          hasSelectedState: true,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('renders labels and captions', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(const BullSteps(steps: _steps, currentIndex: 0)),
    );
    expect(find.text('Amount'), findsOneWidget);
    expect(find.text('Choose how much'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('every step is at least 48 dp tall', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(const BullSteps(steps: _steps, currentIndex: 1)),
    );
    final rows = find.descendant(
      of: find.byType(BullSteps),
      matching: find.byType(IntrinsicHeight),
    );
    expect(rows, findsNWidgets(3));
    for (var index = 0; index < 3; index++) {
      expect(tester.getSize(rows.at(index)).height, greaterThanOrEqualTo(48));
    }
  });

  test('asserts a negative current index at construction', () {
    expect(
      () => BullSteps(steps: _steps, currentIndex: -1),
      throwsAssertionError,
    );
  });

  testWidgets('asserts a current index past the last step at build', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(const BullSteps(steps: _steps, currentIndex: 3)),
    );
    expect(tester.takeException(), isA<AssertionError>());
  });
}
