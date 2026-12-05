import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _header({
  required Widget child,
  BullPatternScheme scheme = BullPatternScheme.bitcoin,
  bool safeAreaTop = true,
  double width = 300,
}) {
  return wrapWithTheme(
    Center(
      child: SizedBox(
        width: width,
        child: BullPatternHeader(
          scheme: scheme,
          safeAreaTop: safeAreaTop,
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('paints the pattern under the child', (tester) async {
    await tester.pumpWidget(
      _header(child: const Text('Header content', key: ValueKey('child'))),
    );
    expect(tester.takeException(), isNull);
    final header = find.byType(BullPatternHeader);
    expect(
      find.descendant(of: header, matching: find.byType(CustomPaint)),
      findsWidgets,
    );
    expect(find.text('Header content'), findsOneWidget);
    final stack = tester.widget<Stack>(
      find.descendant(of: header, matching: find.byType(Stack)).first,
    );
    expect(stack.children.first, isA<Positioned>());
    expect(stack.children.last, isA<SafeArea>());
  });

  testWidgets('builds every scheme without exception', (tester) async {
    for (final scheme in BullPatternScheme.values) {
      await tester.pumpWidget(
        _header(scheme: scheme, child: const SizedBox(height: 10, width: 100)),
      );
      expect(tester.takeException(), isNull, reason: scheme.name);
      expect(
        tester.getSize(find.byType(BullPatternHeader)).height,
        greaterThan(0),
      );
    }
  });

  testWidgets('safeAreaTop consumes the top padding only when set', (
    tester,
  ) async {
    Widget withInset(bool safeAreaTop) => wrapWithTheme(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(top: 44)),
        child: Center(
          child: SizedBox(
            width: 300,
            child: BullPatternHeader(
              safeAreaTop: safeAreaTop,
              child: const SizedBox(height: 10, width: 100),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(withInset(true));
    final insetHeight = tester.getSize(find.byType(BullPatternHeader)).height;
    await tester.pumpWidget(withInset(false));
    final flushHeight = tester.getSize(find.byType(BullPatternHeader)).height;
    expect(insetHeight - flushHeight, 44);
  });

  testWidgets('applies the default padding', (tester) async {
    await tester.pumpWidget(
      _header(
        child: const SizedBox(key: ValueKey('child'), width: 100, height: 10),
      ),
    );
    final header = find.byType(BullPatternHeader);
    final child = find.byKey(const ValueKey('child'));
    expect(tester.getSize(header).height, 32);
    final offset = tester.getTopLeft(child) - tester.getTopLeft(header);
    expect(offset, const Offset(20, 0));
    final padding = find.descendant(
      of: header,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Padding &&
            widget.padding == const EdgeInsets.fromLTRB(20, 0, 20, 22),
      ),
    );
    expect(padding, findsOneWidget);
  });

  testWidgets('does not overflow at 3x text scale', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(3)),
          child: Center(
            child: SizedBox(
              width: 320,
              child: BullPatternHeader(
                child: Column(children: [Text('Balance header')]),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
