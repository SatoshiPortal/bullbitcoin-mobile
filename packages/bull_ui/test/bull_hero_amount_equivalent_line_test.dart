import 'dart:ui' show Rect;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<Rect> fieldRect(
    WidgetTester tester, {
    String? equivalent,
    bool reserve = false,
    bool loading = false,
  }) async {
    final controller = TextEditingController(text: '50');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      wrapWithTheme(
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 390,
            child: BullAmountInput.quoted(
              amountController: controller,
              code: 'EUR',
              decimals: 2,
              equivalent: equivalent,
              reserveEquivalent: reserve,
              equivalentLoading: loading,
            ),
          ),
        ),
      ),
    );
    return tester.getRect(find.byType(BullAmountInput));
  }

  testWidgets('a reserved equivalent line keeps the field from jumping', (
    tester,
  ) async {
    final shown = await fieldRect(tester, equivalent: '≈ 75,000 sats');
    final reserved = await fieldRect(tester, reserve: true);
    final loading = await fieldRect(tester, reserve: true, loading: true);
    final bare = await fieldRect(tester);

    expect(reserved.height, shown.height);
    expect(loading.height, shown.height);
    expect(bare.height, lessThan(shown.height));
  });

  testWidgets('a loading equivalent shows a shimmer, not a blank', (
    tester,
  ) async {
    await fieldRect(tester, reserve: true, loading: true);
    expect(find.byType(BullShimmerLine), findsOneWidget);

    await fieldRect(tester, reserve: true);
    expect(find.byType(BullShimmerLine), findsNothing);
  });
}
