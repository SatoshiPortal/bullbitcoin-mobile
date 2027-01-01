import 'dart:async';

import 'package:address_view/payment_destination.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;

void main() {
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);

  testWidgets(
    'clearing a recognised default payout wins over its in-flight validation',
    (tester) async {
      const address = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
      final changes = <String>[];
      final validations = <String?>[];
      final saved = <String>[];
      final exchange = exchangeForTesting(
        access: fixedAccessForTesting(
          const ExchangeAccessSignedIn(
            ExchangeSession(
              environment: ExchangeEnvironment.mainnet,
              epoch: 1,
              sessionId: 'payout-test',
            ),
          ),
        ),
        getDefaultWallets: () async => const Ok(DefaultWallets()),
        saveDefaultWallet:
            ({
              required walletType,
              required address,
              existingRecipientId,
            }) async {
              saved.add(address);
              return WriteDone(
                DefaultWallet(
                  recipientId: 'new-payout',
                  walletType: walletType,
                  address: address,
                ),
              );
            },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: [
            ...appLocalizationsDelegates,
            ...bullUiLocalizationsDelegates,
            ExchangeLocalizations.delegate,
          ],
          home: Scaffold(
            body: DefaultWalletsEditor(
              exchange: exchange,
              payoutFields: (
                validate: (_, raw) async =>
                    (await const PaymentDestinations().validate(
                      raw,
                      acceptedTypes: {PaymentDestinationType.bitcoin},
                    ))?.address,
                buildField:
                    ({
                      required type,
                      required value,
                      required label,
                      required hint,
                      required enabled,
                      required onChanged,
                      required onValidationChanged,
                    }) => PaymentDestinationField(
                      value: value,
                      label: label,
                      hint: hint,
                      acceptedTypes: const {PaymentDestinationType.bitcoin},
                      enabled: enabled,
                      onChanged: (text) {
                        changes.add(text);
                        onChanged(text);
                      },
                      onValidationChanged: onValidationChanged,
                      onValidated: (destination) =>
                          validations.add(destination?.address),
                    ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final copy = ExchangeLocalizations.of(
        tester.element(find.byType(DefaultWalletsEditor)),
      );
      await tester.tap(
        find.text(copy.exchangeBitcoinWalletsBitcoinAddressLabel),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), address);
      await tester.pumpAndSettle();
      final save = find.widgetWithText(BullButton, copy.save.toUpperCase());
      expect(tester.widget<BullButton>(save).disabled, isFalse);
      expect(validations.last, address);
      final editor = tester.widget<BullPaymentDestinationInput>(
        find.byType(BullPaymentDestinationInput),
      );
      await tester.tap(find.byType(BullValueLink));
      await tester.pumpAndSettle();
      final sheet = find.byType(BullValueSheet);
      expect(sheet, findsOneWidget);
      expect(find.text('Edit'), findsNothing);
      final route = ModalRoute.of(tester.element(sheet));
      expect(route, isNotNull);
      if (route == null) return;
      changes.clear();
      validations.clear();
      // Re-submit A just as the sheet closes, so its real async parser is
      // already running when the sheet's Clear callback is dispatched.
      unawaited(route.completed.then((_) => editor.onCommitted?.call(address)));
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Clear')),
      );
      await tester.pumpAndSettle();
      expect(changes, [address, '']);
      expect(validations, isNotEmpty);
      expect(validations, everyElement(isNull));
      expect(find.byType(BullValueLink), findsNothing);
      expect(tester.widget<BullButton>(save).disabled, isTrue);
      await tester.tap(save, warnIfMissed: false);
      expect(saved, isEmpty);
    },
  );
}
