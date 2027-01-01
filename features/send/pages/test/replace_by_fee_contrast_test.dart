import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send_pages/send_pages.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final (fastest, belowFloor) in [
      (true, false),
      (false, false),
      (false, true),
    ]) {
      testWidgets(
        'RBF choice and editable rate ($brightness, $fastest, $belowFloor)',
        (tester) async {
          final semantics = tester.ensureSemantics();
          final changes = <String>[];
          var broadcasts = 0;
          await tester.pumpWidget(
            MaterialApp(
              theme: testBullThemeData(brightness),
              localizationsDelegates: const [
                SendLocalizations.delegate,
                ...bullUiLocalizationsDelegates,
              ],
              supportedLocales: SendLocalizations.supportedLocales,
              home: ReplaceByFeePage(
                originalSatPerVbyte: 2,
                loading: false,
                onBack: () {},
                onBroadcast: belowFloor ? null : () => broadcasts++,
                options: (
                  fastestSatPerVbyte: 8.5,
                  fastestSelected: fastest,
                  onSelectFastest: () {},
                  customFee: (
                    initialValue: belowFloor ? '2.5' : '3.02',
                    minimumRate: '3.02',
                    selected: !fastest,
                    focusNode: null,
                    previewFor: (_) => (
                      satPerVbyte: belowFloor ? 2.5 : 3.02,
                      warning: belowFloor
                          ? ReplaceByFeeRateWarning.belowFloor
                          : null,
                    ),
                    onChanged: changes.add,
                  ),
                ),
              ),
            ),
          );
          expect(find.byType(BullSegmented), findsOneWidget);
          expect(
            find.byIcon(Icons.radio_button_checked_outlined),
            findsNothing,
          );
          final selection = tester
              .getSemantics(
                find.bySemanticsLabel(
                  RegExp(
                    fastest ? r'^fastest$' : r'^custom fee$',
                    caseSensitive: false,
                  ),
                ),
              )
              .getSemanticsData();
          expect(selection.flagsCollection.isSelected.toBoolOrNull(), isTrue);
          expect(selection.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
          expect(find.text('Fee Rate: 2.0 sat/vbyte'), findsOneWidget);
          expect(
            find.byType(EditableText),
            fastest ? findsNothing : findsOneWidget,
          );
          if (!fastest) {
            final box = tester.getRect(find.byType(BullInputText));
            final label = tester.getRect(find.text('FEE RATE'));
            expect(box.contains(label.center), isTrue);
            expect(
              label.bottom,
              lessThan(tester.getTopLeft(find.byType(EditableText)).dy),
            );
            await tester.enterText(find.byType(EditableText), '4');
            await tester.pump();
            expect(changes, ['4']);
          }
          expect(
            find.text('Minimum 3.02 sat/vB.'),
            belowFloor ? findsOneWidget : findsNothing,
          );
          final button = find.byWidgetPredicate(
            (widget) => widget is BullButton && widget.label == 'Broadcast',
          );
          expect(tester.widget<BullButton>(button).disabled, belowFloor);
          if (!belowFloor) {
            await tester.tap(button);
            expect(broadcasts, 1);
          }
          semantics.dispose();
        },
      );
    }
  }
}
