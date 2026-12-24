import 'package:bb_mobile/generated/novlang/novlang_send_localizations.dart';
import 'package:bb_mobile/localizations.dart' show appLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novlang/novlang.dart';
import 'package:send_pages/send_pages.dart';

void main() {
  for (final (store, platform, superuser, usesAppleCopy) in [
    ('App Store', TargetPlatform.iOS, false, true),
    ('Google Play', TargetPlatform.android, false, false),
    ('App Store superuser', TargetPlatform.iOS, true, false),
  ]) {
    testWidgets('$store resolves Send page copy', (tester) async {
      late SendLocalizations copy;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: [
            NovlangSendLocalizationsDelegate(
              resolveNovlangPolicy(platform, superuser),
            ),
            ...appLocalizationsDelegates,
          ],
          home: Builder(
            builder: (context) {
              copy = SendLocalizations.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(
        [
          copy.bitcoinPriceExchangeRateUnavailable,
          copy.sendErrorAmountAboveMaximum('42'),
          copy.sendErrorAmountBelowMinimum('21'),
          copy.sendErrorAmountBelowSwapLimits,
          copy.sendErrorHardwareWalletCannotSwap,
          copy.sendErrorSwapCreationFailed,
          copy.sendSlowPaymentWarningDescription,
          copy.sendSwapId,
          copy.swapErrorRouteUnavailableGeneric,
          copy.transactionDetailLabelTransferFee,
        ],
        usesAppleCopy
            ? [
                'Rate unavailable. Please try again later.',
                'Amount above maximum transfer limit: 42 sats',
                'Amount below minimum transfer limit: 21 sats',
                'Amount is below transfer limits',
                'Hardware wallets cannot be used for transfers.',
                'Failed to create transfer.',
                'Bitcoin transfers will take time to confirm.',
                'Transfer ID',
                'This transfer is not available.',
                'Transfer Fee',
              ]
            : [
                'Exchange rate unavailable. Please try again later.',
                'Amount above maximum swap limit: 42 sats',
                'Amount below minimum swap limit: 21 sats',
                'Amount is below swap limits',
                'Hardware wallets cannot be used for swaps.',
                'Failed to create swap.',
                'Bitcoin swaps will take time to confirm.',
                'Swap ID',
                'This swap is not available.',
                'Swap fee',
              ],
      );
    });
  }
}
