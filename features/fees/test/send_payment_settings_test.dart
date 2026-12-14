import 'package:bull_ui/testing.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fee_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'extraSwitches render after multipleRecipients with subtitle and semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final changes = <bool>[];
        var switchValue = false;

        Widget buildSettings({
          required bool value,
          bool showStandard = true,
          List<
                ({
                  String title,
                  String? subtitle,
                  bool value,
                  ValueChanged<bool> onChanged,
                })
              >
              extra =
              const [],
        }) => MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          home: Scaffold(
            body: SendPaymentSettings(
              title: 'Advanced settings',
              closeLabel: 'Close',
              feeLabel: 'Network fee',
              feeChoices: const {
                FeeSelection.fastest: 'Fast',
                FeeSelection.economic: 'Economy',
                FeeSelection.custom: 'Custom',
              },
              selectedFee: FeeSelection.fastest,
              feeDetail: const Text('2 sat/vB'),
              editLabel: 'Edit',
              rbfLabel: 'Replace by fee',
              multipleLabel: 'Multiple recipients',
              coinsLabel: 'Coins',
              showReplaceByFee: showStandard,
              showMultipleRecipients: showStandard,
              showCoins: showStandard,
              extraSwitches: extra,
              onClose: () {},
              onFeeSelected: (_) {},
              onReplaceByFee: (_) {},
              onMultipleRecipients: (_) {},
              onCoins: () {},
            ),
          ),
        );

        await tester.pumpWidget(buildSettings(value: false));
        expect(find.text('Use stateless SHRINCS'), findsNothing);

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (_, setState) => buildSettings(
              value: switchValue,
              extra: [
                (
                  title: 'Use stateless SHRINCS',
                  subtitle: 'Costs about 5 times more.',
                  value: switchValue,
                  onChanged: (v) {
                    changes.add(v);
                    setState(() => switchValue = v);
                  },
                ),
              ],
            ),
          ),
        );

        final multiRect = tester.getRect(find.text('Multiple recipients'));
        final titleFinder = find.text('Use stateless SHRINCS');
        final subFinder = find.text('Costs about 5 times more.');
        final coinsRect = tester.getRect(find.text('Coins'));

        expect(tester.getRect(titleFinder).top, greaterThan(multiRect.bottom));
        expect(
          tester.getRect(subFinder).top,
          greaterThan(tester.getRect(titleFinder).bottom),
        );
        expect(coinsRect.top, greaterThan(tester.getRect(subFinder).bottom));

        final subStyle = tester.widget<Text>(subFinder).style;
        expect(subStyle?.fontWeight, FontWeight.w400);
        expect(subStyle?.color, testBullTheme.onSurfaceVariant);

        final node = tester.getSemantics(
          find.bySemanticsLabel(
            'Use stateless SHRINCS\nCosts about 5 times more.',
          ),
        );
        expect(
          node,
          matchesSemantics(
            label: 'Use stateless SHRINCS\nCosts about 5 times more.',
            hasToggledState: true,
            isToggled: false,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ),
        );

        await tester.tap(titleFinder);
        await tester.pumpAndSettle();
        expect(changes, [true]);
        expect(
          tester.getSemantics(
            find.bySemanticsLabel(
              'Use stateless SHRINCS\nCosts about 5 times more.',
            ),
          ),
          matchesSemantics(
            label: 'Use stateless SHRINCS\nCosts about 5 times more.',
            hasToggledState: true,
            isToggled: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ),
        );

        await tester.pumpWidget(
          buildSettings(
            value: false,
            showStandard: false,
            extra: [
              (
                title: 'Use stateless SHRINCS',
                subtitle: 'Costs about 5 times more.',
                value: false,
                onChanged: (_) {},
              ),
            ],
          ),
        );
        expect(find.text('Use stateless SHRINCS'), findsOneWidget);
        expect(find.text('Costs about 5 times more.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );
}
