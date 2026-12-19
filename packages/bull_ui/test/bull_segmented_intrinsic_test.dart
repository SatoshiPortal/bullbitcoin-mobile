import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final outlined in [false, true]) {
    testWidgets('a ${outlined ? 'outlined ' : ''}segmented control lives in a '
        'scrollable column at its own height', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          Column(
            children: [
              BullSegmented(
                key: const Key('plain'),
                items: const {'a', 'b'},
                outlined: outlined,
                onSelected: (_) {},
              ),
              Expanded(
                child: BullScrollableColumn(
                  children: [
                    BullSegmented(
                      key: const Key('scrolled'),
                      items: const {'a', 'b'},
                      outlined: outlined,
                      onSelected: (_) {},
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(const Key('scrolled'))).height,
        tester.getSize(find.byKey(const Key('plain'))).height,
      );
    });
  }
}
