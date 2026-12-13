import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<(ExchangeLocalizations, String)> _translateRefusal(
  WidgetTester tester,
  ExchangeRefusal refusal,
) async {
  late ExchangeLocalizations labels;
  late String translated;

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [
        ExchangeLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: ExchangeLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          labels = ExchangeLocalizations.of(context);
          translated = refusal.toTranslated(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );

  return (labels, translated);
}

void main() {
  group('ExchangeRefusalL10n', () {
    testWidgets('translates minimum and maximum order limit refusals', (
      tester,
    ) async {
      final (minLabels, minMessage) = await _translateRefusal(
        tester,
        const OrderLimitRefusal(
          ExchangeOrderLimit(
            ExchangeOrderAmountBound.minimum,
            20,
            FiatLimitCurrency(FiatCurrency.cad),
          ),
        ),
      );
      expect(minMessage, minLabels.exchangeOrderBelowMinimum('20.0', 'CAD'));

      final (maxLabels, maxMessage) = await _translateRefusal(
        tester,
        const OrderLimitRefusal(
          ExchangeOrderLimit(
            ExchangeOrderAmountBound.maximum,
            500,
            FiatLimitCurrency(FiatCurrency.eur),
          ),
        ),
      );
      expect(maxMessage, maxLabels.exchangeOrderAboveMaximum('500.0', 'EUR'));
    });

    testWidgets('translates inactive payee refusal', (tester) async {
      final (labels, message) = await _translateRefusal(
        tester,
        const PayeeInactiveRefusal(),
      );
      expect(message, labels.exchangePayeeInactive);
    });

    testWidgets(
      'translates address field validation refusals as invalid address',
      (tester) async {
        for (final field in [
          'address',
          'recipient.address',
          'toAddress',
          'bitcoinAddress',
          'payoutAddress',
        ]) {
          final (labels, message) = await _translateRefusal(
            tester,
            FieldValidationRefusal({field: 'ERR_VALIDATION_INVALID'}),
          );
          expect(
            message,
            labels.exchangeStepInvalidAddress,
            reason: 'Expected address validation copy for field $field',
          );
        }
      },
    );

    testWidgets(
      'translates non-address field validation refusals with field names',
      (tester) async {
        final (labels, message) = await _translateRefusal(
          tester,
          const FieldValidationRefusal({
            'iban': 'ERR_VALIDATION_INVALID',
            'bic': 'ERR_VALIDATION_REQUIRED',
          }),
        );
        expect(message, labels.exchangeStepInvalidFields('iban, bic'));
      },
    );

    testWidgets('falls back to generic refusal when field map is empty', (
      tester,
    ) async {
      final (labels, message) = await _translateRefusal(
        tester,
        const FieldValidationRefusal({}),
      );
      expect(message, labels.exchangeStepWriteRefused);
    });

    testWidgets('translates generic refusal and WriteProblemRefused', (
      tester,
    ) async {
      final (labels, message) = await _translateRefusal(
        tester,
        const GenericRefusal(rpcCode: -32000, apiCode: 'ERR_UNKNOWN'),
      );
      expect(message, labels.exchangeStepWriteRefused);

      late String problemText;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            ExchangeLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: ExchangeLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              problemText = const WriteProblemRefused(
                FieldValidationRefusal({'toAddress': 'ERR_VALIDATION_INVALID'}),
              ).toTranslated(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(problemText, labels.exchangeStepInvalidAddress);
    });
  });
}
