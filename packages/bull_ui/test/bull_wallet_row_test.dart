import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _row({
  String title = 'Bitcoin',
  String? subtitle,
  Widget? detail,
  IconData? iconData = BullIcons.currencyBitcoin,
  Color? tagColor,
  String? value,
  Widget? trailing,
  bool showChevron = false,
  bool showDivider = true,
  VoidCallback? onTap,
}) {
  return wrapWithTheme(
    Center(
      child: SizedBox(
        width: 360,
        child: BullWalletRow(
          title: title,
          subtitle: subtitle,
          detail: detail,
          iconData: iconData,
          tagColor: tagColor,
          value: value,
          trailing: trailing,
          showChevron: showChevron,
          showDivider: showDivider,
          onTap: onTap,
        ),
      ),
    ),
  );
}

Border _rowBorder(WidgetTester tester) {
  final container = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(BullWalletRow),
          matching: find.byType(Container),
        )
        .first,
  );
  final decoration = container.decoration! as BoxDecoration;
  return decoration.border! as Border;
}

void main() {
  group('BullWalletRow', () {
    testWidgets('renders the title, subtitle, value and leading icon', (
      tester,
    ) async {
      await tester.pumpWidget(
        _row(subtitle: 'On-chain savings', value: '49,999,984'),
      );

      expect(find.text('Bitcoin'), findsOneWidget);
      expect(find.text('On-chain savings'), findsOneWidget);
      expect(find.text('49,999,984'), findsOneWidget);
      expect(find.byIcon(BullIcons.currencyBitcoin), findsOneWidget);
      expect(
        tester.getSize(find.byType(BullWalletRow)).height,
        greaterThanOrEqualTo(BullWalletRow.height),
      );
      final border = _rowBorder(tester);
      expect(border.bottom.width, 1);
      expect(border.bottom.color, testBullTheme.border);
    });

    testWidgets('taps fire onTap once', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_row(onTap: () => taps++));

      await tester.tap(find.text('Bitcoin'));

      expect(taps, 1);
    });

    testWidgets('exposes one button labelled with the title and value', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _row(subtitle: 'On-chain savings', value: '49,999,984', onTap: () {}),
      );

      final finder = find.bySemanticsLabel(RegExp('Bitcoin'));
      expect(finder, findsOneWidget);
      final node = tester.getSemantics(finder);
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.label, contains('Bitcoin'));
      expect(node.label, contains('49,999,984'));
      expect(node.label, contains('On-chain savings'));
      handle.dispose();
    });

    testWidgets(
      'tagColor draws the 3 px bar and showDivider removes the hairline',
      (tester) async {
        const tagColor = Color(0xFFC50909);
        await tester.pumpWidget(_row(tagColor: tagColor));
        var border = _rowBorder(tester);
        expect(border.left.width, 3);
        expect(border.left.color, tagColor);
        expect(border.bottom.width, 1);

        await tester.pumpWidget(_row(tagColor: tagColor, showDivider: false));
        border = _rowBorder(tester);
        expect(border.left.width, 3);
        expect(border.bottom.width, 0);
      },
    );

    testWidgets('showChevron adds the muted chevron', (tester) async {
      await tester.pumpWidget(_row());
      expect(find.byIcon(BullIcons.chevronRight), findsNothing);

      await tester.pumpWidget(_row(showChevron: true));
      expect(find.byIcon(BullIcons.chevronRight), findsOneWidget);
    });

    testWidgets('a trailing widget wins over the value', (tester) async {
      await tester.pumpWidget(
        _row(value: '49,999,984', trailing: const Text('Default')),
      );

      expect(find.text('Default'), findsOneWidget);
      expect(find.text('49,999,984'), findsNothing);
    });

    testWidgets('detail renders eight pixels below the title', (tester) async {
      const detailKey = ValueKey('detail');
      await tester.pumpWidget(
        _row(detail: const BullProgressBar(key: detailKey, value: 0.5)),
      );

      expect(find.byKey(detailKey), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(detailKey)).dy,
        tester.getBottomLeft(find.text('Bitcoin')).dy + 8,
      );
    });

    test('rejects subtitle and detail together', () {
      expect(
        () => BullWalletRow(
          title: 'Bitcoin',
          subtitle: 'On-chain savings',
          detail: const BullProgressBar(value: 0.5),
        ),
        throwsAssertionError,
      );
    });

    testWidgets('does not overflow at 3x text scale in a 360 wide row', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(3)),
              child: const Center(
                child: SizedBox(
                  width: 360,
                  child: BullWalletRow(
                    title: 'Bitcoin savings account',
                    subtitle: 'A long subtitle that must ellipsize',
                    iconData: BullIcons.currencyBitcoin,
                    tagColor: Color(0xFFC50909),
                    value: '49,999,984',
                    showChevron: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
