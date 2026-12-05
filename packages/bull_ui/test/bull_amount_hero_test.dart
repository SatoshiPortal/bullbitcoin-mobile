import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _amount = '50,949,246';
const _unit = 'SATS';
const _fiat = r'$30,759.07';
const _fiatUnit = 'USD';
const _label = 'Available balance';

Widget _hero({
  String amount = _amount,
  String? fiat = _fiat,
  String? fiatUnit = _fiatUnit,
  bool placeholder = false,
  BullAmountAlign align = BullAmountAlign.start,
  BullSurfaceTone tone = BullSurfaceTone.paper,
  VoidCallback? onUnitTap,
  VoidCallback? onFiatTap,
  VoidCallback? onFlip,
  String? flipSemanticsLabel,
}) {
  return wrapWithTheme(
    Center(
      child: BullAmountHero(
        amount: amount,
        unit: _unit,
        fiat: fiat,
        fiatUnit: fiatUnit,
        label: _label,
        tone: tone,
        align: align,
        placeholder: placeholder,
        onUnitTap: onUnitTap,
        onFiatTap: onFiatTap,
        onFlip: onFlip,
        flipSemanticsLabel: flipSemanticsLabel,
      ),
    ),
  );
}

void main() {
  testWidgets('renders the amount, its unit and the fiat line', (tester) async {
    await tester.pumpWidget(_hero());
    expect(tester.takeException(), isNull);
    expect(find.text(_amount), findsOneWidget);
    expect(find.text(_unit), findsOneWidget);
    expect(find.text(_fiat), findsOneWidget);
    expect(find.text(' $_fiatUnit'), findsOneWidget);
    expect(find.text(_label.toUpperCase()), findsOneWidget);
  });

  testWidgets('unit, ticker and flip fire their callbacks exactly once', (
    tester,
  ) async {
    var unitTaps = 0;
    var fiatTaps = 0;
    var flips = 0;
    await tester.pumpWidget(
      _hero(
        onUnitTap: () => unitTaps += 1,
        onFiatTap: () => fiatTaps += 1,
        onFlip: () => flips += 1,
      ),
    );
    await tester.tap(find.text(_unit));
    await tester.pump();
    expect(unitTaps, 1);
    await tester.tap(find.text(' $_fiatUnit'));
    await tester.pump();
    expect(fiatTaps, 1);
    await tester.tap(find.byIcon(BullIcons.swapHoriz));
    await tester.pump();
    expect(flips, 1);
  });

  testWidgets('placeholder uses the resolved border colour', (tester) async {
    await tester.pumpWidget(_hero(amount: '0', placeholder: true));
    final border = tester.element(find.byType(BullAmountHero)).bull.border;
    final amount = tester.widget<Text>(find.text('0'));
    expect(amount.style?.color, border);
  });

  testWidgets('paper and ink resolve different text colours', (tester) async {
    await tester.pumpWidget(_hero());
    final paper = tester.widget<Text>(find.text(_amount)).style?.color;
    await tester.pumpWidget(_hero(tone: BullSurfaceTone.ink));
    final ink = tester.widget<Text>(find.text(_amount)).style?.color;
    expect(paper, isNot(ink));
    expect(paper, testBullTheme.text);
    expect(ink, BullPatternInk.text);
  });

  testWidgets('centre align centres the amount on the column', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const Center(
          child: SizedBox(
            width: 320,
            child: BullAmountHero(
              amount: _amount,
              unit: _unit,
              fiat: _fiat,
              fiatUnit: _fiatUnit,
              label: _label,
              align: BullAmountAlign.center,
            ),
          ),
        ),
      ),
    );
    final hero = tester.getCenter(find.byType(BullAmountHero)).dx;
    final amount = tester.getCenter(find.text(_amount)).dx;
    expect(amount, closeTo(hero, 0.5));
  });

  testWidgets('announces label, amount and fiat with its ticker', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_hero());
      expect(
        find.bySemanticsLabel('$_label, $_amount $_unit, $_fiat $_fiatUnit'),
        findsOneWidget,
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('keeps each interactive part separately named', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_hero(onUnitTap: () {}, onFiatTap: () {}));
      expect(find.bySemanticsLabel(_unit), findsOneWidget);
      expect(find.bySemanticsLabel(_fiatUnit), findsOneWidget);
      expect(find.text(_amount), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('renders the flip without a fiat value', (tester) async {
    var flips = 0;
    await tester.pumpWidget(
      _hero(
        fiat: null,
        fiatUnit: null,
        onFlip: () => flips += 1,
        flipSemanticsLabel: 'Switch input',
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text(_fiat), findsNothing);
    await tester.tap(find.byIcon(BullIcons.swapHoriz));
    await tester.pump();
    expect(flips, 1);
  });

  testWidgets('names the flip from the caller label', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        _hero(onFlip: () {}, flipSemanticsLabel: 'Switch input'),
      );
      expect(find.bySemanticsLabel('Switch input'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('does not overflow at 3x text scale', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3)),
          child: Center(
            child: SizedBox(
              width: 320,
              child: BullAmountHero(
                amount: '50,949,246,123,456,789',
                unit: _unit,
                fiat: r'$30,759,123,456.78',
                fiatUnit: _fiatUnit,
                label: _label,
                onFlip: () {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
