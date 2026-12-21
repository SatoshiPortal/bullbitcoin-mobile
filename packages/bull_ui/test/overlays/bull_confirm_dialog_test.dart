import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_app.dart';

void main() {
  for (final width in [320.0, 360.0]) {
    testWidgets(
      'stacks long confirm action without ellipsizing at ${width.toInt()} dp',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late BuildContext hostContext;
        await tester.pumpWidget(
          wrapWithTheme(
            Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final future = BullConfirmDialog.show(
          hostContext,
          title: 'Scan unavailable',
          message: 'Could not check Bitcoin transaction history.',
          cancelLabel: 'Retry',
          confirmLabel: 'Continue without checking',
        );
        await tester.pumpAndSettle();

        final confirmFinder = find.text('CONTINUE WITHOUT CHECKING');
        final cancelFinder = find.text('RETRY');
        expect(confirmFinder, findsOneWidget);
        expect(cancelFinder, findsOneWidget);

        final paragraph = tester.renderObject<RenderParagraph>(confirmFinder);
        expect(paragraph.didExceedMaxLines, isFalse);

        // Actions are stacked vertically rather than cramped side by side.
        expect(
          tester.getRect(confirmFinder).bottom,
          lessThanOrEqualTo(tester.getRect(cancelFinder).top),
        );

        await tester.tap(confirmFinder);
        await tester.pumpAndSettle();
        expect(await future, isTrue);
      },
    );
  }
}
