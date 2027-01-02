import 'package:satoshifier/satoshifier.dart';
import 'package:address_view/src/domain/validate_payment_destination_usecase.dart';
import 'package:address_view/src/domain/payment_destination.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'retains complete BIP21 request and amount while exposing address',
    () async {
      const raw =
          'bitcoin:address?amount=0.000025&pj=https%3A%2F%2Fexample.com';
      final usecase = ValidatePaymentDestinationUsecase(
        parse: (_) async => const Satoshifier.bip21(
          scheme: 'bitcoin',
          network: Network.bitcoinMainnet,
          uri: raw,
          address: 'address',
          sats: 2500,
          pj: 'https://example.com',
        ),
      );
      final result = await usecase.execute(
        raw,
        acceptedTypes: {PaymentDestinationType.bitcoin},
      );
      expect(result?.raw, raw);
      expect(result?.address, 'address');
      expect(result?.amountSat, 2500);
    },
  );

  test('Lightning address fields refuse Bitcoin and invoices', () async {
    for (final request in <Satoshifier>[
      const Satoshifier.bitcoinAddress(
        address: 'address',
        network: Network.bitcoinMainnet,
      ),
      const Satoshifier.bolt11(
        invoice: 'invoice',
        sats: 2500,
        paymentHash: 'hash',
        expiresAt: 9999999999,
        isTestnet: false,
      ),
    ]) {
      final usecase = ValidatePaymentDestinationUsecase(
        parse: (_) async => request,
      );
      expect(
        await usecase.execute(
          'payload',
          acceptedTypes: {PaymentDestinationType.lightningAddress},
        ),
        isNull,
      );
    }
  });

  test('an invoice keeps its amount and expiry where it is accepted', () async {
    for (final (amount, expected) in [(2500, 2500), (0, null)]) {
      final result =
          await ValidatePaymentDestinationUsecase(
            parse: (_) async => Satoshifier.bolt11(
              invoice: 'lnbc1',
              sats: amount,
              paymentHash: 'hash',
              expiresAt: 1800000000,
              isTestnet: false,
            ),
          ).execute(
            'lnbc1',
            acceptedTypes: {PaymentDestinationType.lightningInvoice},
          );
      expect(result?.address, 'lnbc1');
      expect(result?.amountSat, expected);
      expect(
        result?.expiresAt,
        DateTime.fromMillisecondsSinceEpoch(1800000000000, isUtc: true),
      );
    }
  });

  test('an invoice says when its amount is not whole sats', () async {
    for (final (msats, fraction) in [(2500000, false), (2499500, true)]) {
      final result =
          await ValidatePaymentDestinationUsecase(
            parse: (_) async => Satoshifier.bolt11(
              invoice: 'lnbc1',
              sats: 2500,
              msats: msats,
              paymentHash: 'hash',
              expiresAt: 1800000000,
              isTestnet: false,
            ),
          ).execute(
            'lnbc1',
            acceptedTypes: {PaymentDestinationType.lightningInvoice},
          );
      expect(result?.hasFraction, fraction);
    }
  });

  test('a destination says which network it belongs to', () async {
    for (final network in Network.values) {
      final result =
          await ValidatePaymentDestinationUsecase(
            parse: (_) async => network.isBitcoin
                ? Satoshifier.bitcoinAddress(address: 'a', network: network)
                : Satoshifier.liquidAddress(address: 'a', network: network),
          ).execute(
            'a',
            acceptedTypes: {
              PaymentDestinationType.bitcoin,
              PaymentDestinationType.liquid,
            },
          );
      expect(result?.isTestnet, network.isTestnet, reason: network.name);
    }
  });

  test('a link that only Ark can pay is refused', () async {
    final validator = ValidatePaymentDestinationUsecase(
      parse: (_) async => const Satoshifier.bip21(
        scheme: 'bitcoin',
        uri: 'bitcoin:?ark=ark1payload',
        address: null,
        network: null,
      ),
    );
    expect(
      await validator.execute(
        'bitcoin:?ark=ark1payload',
        acceptedTypes: PaymentDestinationType.values.toSet(),
      ),
      isNull,
    );
  });

  test('LNURL is admitted only when the consumer supports it', () async {
    final usecase = ValidatePaymentDestinationUsecase(
      parse: (_) async => const Satoshifier.lnurl(address: 'lnurl1payload'),
    );
    expect(
      await usecase.execute(
        'lnurl1payload',
        acceptedTypes: {PaymentDestinationType.lightningAddress},
        allowLnurl: false,
      ),
      isNull,
    );
    expect(
      (await usecase.execute(
        'lnurl1payload',
        acceptedTypes: {PaymentDestinationType.lightningAddress},
      ))?.isLnurl,
      isTrue,
    );
  });

  test('invalid input remains a validation refusal', () async {
    final usecase = ValidatePaymentDestinationUsecase(
      parse: (_) async => throw const FormatException(),
    );
    expect(
      await usecase.execute(
        'invalid',
        acceptedTypes: {PaymentDestinationType.bitcoin},
      ),
      isNull,
    );
  });
}
