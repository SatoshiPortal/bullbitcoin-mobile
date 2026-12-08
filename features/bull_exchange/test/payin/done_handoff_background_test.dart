import 'package:bull_exchange/src/payin/ui/done_handoff.dart';
import 'package:bull_ui/app_theme.dart' show AppColors;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the handoff page is OLED black even in the light theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.light,
          extensions: testBullExtensions,
        ),
        home: ExchangeDoneHandoff(orderId: 'o-1', openOrder: (_, _) {}),
      ),
    );
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, AppColors.dark.background);
    expect(scaffold.backgroundColor, isNot(AppColors.light.background));
  });
}
