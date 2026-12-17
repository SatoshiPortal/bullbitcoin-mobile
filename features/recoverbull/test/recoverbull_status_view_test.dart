import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/widgets/recoverbull_widgets.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:bull_ui/testing.dart' show testBullExtensions;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the content ends above the pinned button on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: RecoverBullFeature.localizationsDelegates,
        supportedLocales: RecoverBullLocalizations.supportedLocales,
        home: RecoverBullStatusView(
          title: 'Wallet recovered',
          description: 'Your wallet is back.',
          buttonText: 'Got it',
          onTap: () {},
          extras: [
            for (var i = 0; i < 6; i++)
              SizedBox(height: 120, child: Text('Notice $i')),
          ],
        ),
      ),
    );
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -3000),
    );
    await tester.pumpAndSettle();
    final button = find.widgetWithText(BullButton, 'Got it');
    expect(
      tester.getTopLeft(find.text('Notice 5')).dy + 120,
      lessThanOrEqualTo(tester.getTopLeft(button).dy),
    );
  });
}
