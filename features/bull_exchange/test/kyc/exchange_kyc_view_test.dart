import 'package:exchange_pages/exchange_pages.dart';
import 'package:bull_exchange/src/kyc/exchange_kyc_host.dart';
import 'package:bull_exchange/src/kyc/exchange_kyc_view.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullThemeX, bullUiLocalizationsDelegate;
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

void main() {
  testWidgets('KYC configuration failure keeps the atlas layout contract', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const copy = 'Could not load verification. Tap to retry.';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          ExchangeLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...ExchangeLocalizations.localizationsDelegates,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Scaffold(
          extendBodyBehindAppBar: true,
          body: ExchangeKycView(
            host: ExchangeKycHost(
              loadConfiguration: () async =>
                  const Err(ExchangeUnexpectedFailure()),
              failureMessage: (_, _) => copy,
              onExit: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final close = tester.getRect(find.byTooltip('Close'));
    final message = tester.getRect(find.text(copy));
    final retry = tester.getRect(find.byType(BullButton));
    expect(close.size, const Size.square(48));
    expect(message.top, greaterThan(close.bottom));
    expect(retry.top, greaterThan(message.bottom));
    expect(retry.height, greaterThanOrEqualTo(48));
    final context = tester.element(find.text(copy));
    final style = tester.widget<Text>(find.text(copy)).style;
    expect(style?.color, context.bull.error);
  });
}
