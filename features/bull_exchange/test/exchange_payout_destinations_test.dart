import 'package:address_view/payment_destination.dart';
import 'package:bull_exchange/src/exchange_payout_destinations.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show
        BuyAddressInvalid,
        BuyInvoiceExpired,
        BuyInvoiceFraction,
        BuyLnurlUnsupported;
import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart'
    show Destination, DestinationAddress, DestinationInvoice;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show Err, Failure, Ok, Result;

void main() {
  PaymentDestinationField payoutField(BtcNetwork type) =>
      exchangePurchasePayoutField(
        type: type,
        value: '',
        label: 'label',
        hint: 'hint',
        enabled: true,
        onChanged: (_) {},
        onValidated: (_) {},
      ) as PaymentDestinationField;

  test('lightning payout field accepts LNURL like the limit order base', () {
    expect(payoutField(BtcNetwork.lightning).allowLnurl, isTrue);
  });

  test('bitcoin payout field keeps accepting LNURL for purchases', () {
    expect(payoutField(BtcNetwork.bitcoin).allowLnurl, isTrue);
  });

  group('exchangeDestinationOf', () {
    final now = DateTime.utc(2026, 12, 30);

    Result<Destination, Failure> of(
      PaymentDestinationType type,
      String address, {
      bool isLnurl = false,
      bool parsedTestnet = false,
      bool isTestnet = false,
      int? amountSat,
      bool hasFraction = false,
      DateTime? expiresAt,
    }) => withClock(
      Clock.fixed(now),
      () => exchangeDestinationOf(
        PaymentDestination(
          raw: address,
          address: address,
          type: type,
          isTestnet: parsedTestnet,
          isLnurl: isLnurl,
          amountSat: amountSat,
          hasFraction: hasFraction,
          expiresAt: expiresAt,
        ),
        isTestnet: isTestnet,
      ),
    );

    Matcher accepted(Destination destination) => isA<Ok<Destination, Failure>>()
        .having((result) => result.value, 'value', destination);

    test('an address goes over its own network', () {
      for (final (type, network) in [
        (PaymentDestinationType.bitcoin, BtcNetwork.bitcoin),
        (PaymentDestinationType.liquid, BtcNetwork.liquid),
        (PaymentDestinationType.lightningAddress, BtcNetwork.lightning),
      ]) {
        expect(
          of(type, 'address'),
          accepted(DestinationAddress(network, 'address')),
        );
      }
    });

    test('an invoice for a fraction of a sat is refused', () {
      expect(
        of(
          PaymentDestinationType.lightningInvoice,
          'lnbc1invoice',
          amountSat: 2501,
          hasFraction: true,
        ),
        isA<Err<Destination, Failure>>().having(
          (result) => result.failure,
          'failure',
          isA<BuyInvoiceFraction>(),
        ),
      );
    });

    test('an invoice keeps its amount and expiry', () {
      final expiresAt = now.add(const Duration(minutes: 1));
      expect(
        of(
          PaymentDestinationType.lightningInvoice,
          'lnbc1invoice',
          amountSat: 2500,
          expiresAt: expiresAt,
        ),
        accepted(
          DestinationInvoice(
            'lnbc1invoice',
            amountSat: 2500,
            expiresAt: expiresAt,
          ),
        ),
      );
    });

    test('what the exchange cannot pay is refused, by reason', () {
      const lightning = PaymentDestinationType.lightningAddress;
      const invoice = PaymentDestinationType.lightningInvoice;
      Matcher refusedAs<T>() => isA<Err<Destination, Failure>>().having(
        (result) => result.failure,
        'failure',
        isA<T>(),
      );
      expect(
        exchangeDestinationOf(null, isTestnet: false),
        refusedAs<BuyAddressInvalid>(),
      );
      expect(
        of(lightning, 'lnurl1code', isLnurl: true),
        refusedAs<BuyLnurlUnsupported>(),
      );
      expect(
        of(invoice, 'lnbc1invoice', expiresAt: now),
        refusedAs<BuyInvoiceExpired>(),
      );
    });

    test('a destination of the other network is refused', () {
      for (final type in PaymentDestinationType.values) {
        for (final isTestnet in [false, true]) {
          // A Lightning address names no network.
          final anywhere = type == PaymentDestinationType.lightningAddress;
          expect(
            of(
              type,
              'payload',
              parsedTestnet: !isTestnet,
              isTestnet: isTestnet,
            ),
            anywhere
                ? isA<Ok<Destination, Failure>>()
                : isA<Err<Destination, Failure>>().having(
                    (result) => result.failure,
                    'failure',
                    isA<BuyAddressInvalid>(),
                  ),
          );
          expect(
            of(type, 'payload', parsedTestnet: isTestnet, isTestnet: isTestnet),
            isA<Ok<Destination, Failure>>(),
          );
        }
      }
    });
  });
}
