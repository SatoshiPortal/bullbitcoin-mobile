import 'package:bb_mobile/generated/novlang/novlang_receive_localizations.dart';
import 'package:bb_mobile/localizations.dart' show appLocalizationsDelegates;
import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novlang/novlang.dart';
import 'package:receive_pages/receive_pages.dart';

void main() {
  for (final (store, platform, superuser, id, fee, title) in [
    (
      'App Store',
      TargetPlatform.iOS,
      false,
      'Transfer ID',
      'Transfer Fee',
      'Transfer',
    ),
    (
      'Google Play',
      TargetPlatform.android,
      false,
      'Swap ID',
      'Swap fee',
      'Swap',
    ),
    (
      'App Store superuser',
      TargetPlatform.iOS,
      true,
      'Swap ID',
      'Swap fee',
      'Swap',
    ),
  ]) {
    for (final (referenceKind, label, otherLabel) in [
      (ReceiveFeeReferenceKind.swapId, id, title),
      (ReceiveFeeReferenceKind.transfer, title, id),
    ]) {
      testWidgets('$store Receive fees render ${referenceKind.name}', (
        tester,
      ) async {
        final policy = resolveNovlangPolicy(platform, superuser);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.dark),
            locale: const Locale('en'),
            localizationsDelegates: [
              NovlangReceiveLocalizationsDelegate(policy),
              ...appLocalizationsDelegates,
            ],
            home: Scaffold(
              body: ReceiveFeesSection(
                onClose: () {},
                pending: false,
                fees: const [
                  (
                    kind: ReceiveFeeKind.transfer,
                    amount: (sats: 42, fiat: null, fiatCurrencyCode: 'USD'),
                  ),
                ],
                referenceKind: referenceKind,
                reference: 'receive-reference',
                onCopyReference: () {},
              ),
            ),
          ),
        );

        expect(find.text(label), findsOneWidget);
        expect(find.text(fee), findsOneWidget);
        expect(find.text(otherLabel), findsNothing);
      });
    }
  }
}
