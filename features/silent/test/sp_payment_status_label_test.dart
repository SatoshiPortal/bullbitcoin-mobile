import 'package:silent_pages/silent_pages.dart'
    show
        SilentLocalizations,
        SpTransactionDirectionDisplay,
        SpTransactionStatusDisplay,
        SpWalletDetailPage;
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('dates a verified payment in the app language', (tester) async {
    final paymentTime = DateTime(2026, 12, 17, 19, 8);
    final dayKey = DateUtils.dateOnly(paymentTime).millisecondsSinceEpoch;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          SilentLocalizations.delegate,
          BullUiLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: SpWalletDetailPage(
          balance: const SizedBox.shrink(),
          isLoading: false,
          historyByDay: {
            dayKey: [
              (
                id: 'a' * 64,
                direction: SpTransactionDirectionDisplay.receive,
                status: SpTransactionStatusDisplay.verified,
                hasSpOutput: true,
                amountSat: 1000,
                timestamp: paymentTime,
                onTap: () {},
              ),
            ],
          },
          onRefresh: () async {},
          onBack: () {},
          onSettings: () {},
          onCoins: () {},
          onScan: () {},
          onHeaderValidation: () {},
          onReceive: () {},
          onSend: () {},
        ),
      ),
    );

    expect(find.text('19:08'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Confirm')), findsOneWidget);
  });
}
