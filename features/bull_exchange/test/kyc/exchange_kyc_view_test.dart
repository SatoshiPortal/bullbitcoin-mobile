import 'package:bull_exchange/src/kyc/exchange_kyc_host.dart';
import 'package:bull_exchange/src/kyc/exchange_kyc_view.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullInfoCard, BullThemeX, BullTypographyX;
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
    final card = find.byType(BullInfoCard);
    final bounds = tester.getRect(card);
    expect(close.size, const Size.square(48));
    expect(bounds.top, close.bottom);
    expect(bounds.width, 390);
    expect(bounds.height, greaterThanOrEqualTo(48));
    final context = tester.element(card);
    final style = tester.widget<Text>(find.text(copy)).style;
    expect(style?.fontSize, context.bullType.body.fontSize);
    expect(style?.fontFamily, context.bullType.body.fontFamily);
    expect(style?.color, context.bull.onSurfaceVariant);
    expect(style?.fontWeight, FontWeight.normal);
  });
}
