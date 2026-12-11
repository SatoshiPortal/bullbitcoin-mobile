import 'package:address_view/payment_destination.dart'
    show DetectBitcoinStringUsecase;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart'
    show AssetConstants, LiquidNetwork, NetworkEnv;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:satoshifier/payment_request.dart'
    show Bip21PaymentRequest, LnAddressPaymentRequest;
import 'package:send/src/payment/domain/incoming_payment_link.dart';

void main() {
  test('normalizes only the scheme and Lightning address separator', () {
    const payload = 'TB1QABC?label=Coffee%20%26%20Tea&amount=0.001';
    expect(
      IncomingPaymentLink.parse('BITCOIN:$payload')?.input,
      'bitcoin:$payload',
    );
    for (final separator in ['@', '%40']) {
      expect(
        IncomingPaymentLink.parse(
          'LIGHTNING:Alice%2BWallet${separator}example.com',
        )?.input,
        'lightning:Alice%2BWallet@example.com',
      );
    }
    expect(
      IncomingPaymentLink.parse('lightning:LNURL1QABC')?.input,
      'lightning:LNURL1QABC',
    );
  });

  test('rejects unsupported and malformed envelopes before routing', () {
    for (final raw in [
      '',
      '/send',
      'bitcoin:',
      'bitcoin://tb1qabc',
      'bitcoin:abc/def',
      'bitcoin:abc?label=%',
      'bitcoin:abc?label=%FF',
      'bitcoin:abc?label=new\nline',
      'bitcoin:abc?label=raw space',
      'bitcoin:abc#fragment',
      'bitcoin:abc?amount=1&amount=2',
      'bitcoin:abc?Amount=1&%61mount=2',
      'bitcoin:abc?%72eq-unknown=1',
      'https://example.com/send',
      'mailto:alice@example.com',
      'lnurl:lnurl1abc',
      'alice@example.com',
      'lightning:lno1abc',
      'lightning:lnurl1abc?other=1',
      'lightning:alice@example.com/path',
      'bitcoin:${'a' * 8192}',
    ]) {
      expect(
        IncomingPaymentLink.parse(raw),
        isNull,
        reason: raw.split(':').first,
      );
    }
  });

  test(
    'Liquid allows only the L-BTC asset on the network named by the scheme',
    () {
      for (final (scheme, network, asset) in [
        ('liquidnetwork', NetworkEnv.mainnet, AssetConstants.lbtcMainnet),
        ('liquidtestnet', NetworkEnv.testnet, AssetConstants.lbtcTestnet),
      ]) {
        bool? allows(String query, NetworkEnv env) =>
            IncomingPaymentLink.parse('$scheme:destination$query')
                ?.supports(env);
        expect(allows('', network), isTrue);
        expect(allows('?assetid=${asset.toUpperCase()}', network), isTrue);
        expect(allows('?assetid=${'0' * 64}', network), isFalse);
        expect(allows('?assetid=', network), isFalse);
        for (final other in NetworkEnv.values.where(
          (value) => value != network,
        )) {
          expect(allows('', other), isFalse);
        }
      }
      expect(
        IncomingPaymentLink.parse(
          'bitcoin:abc?assetid=${AssetConstants.lbtcMainnet}',
        )?.supports(NetworkEnv.mainnet),
        isFalse,
      );
    },
  );

  test('checks concrete invoice prefixes, including a unified URI', () {
    for (final (prefix, network) in [
      ('lnbc10u', NetworkEnv.mainnet),
      ('lntb', NetworkEnv.testnet),
      ('lnbcrt', NetworkEnv.regtest),
    ]) {
      for (final raw in [
        'lightning:${prefix}1qabc',
        'bitcoin:abc?lightning=${prefix}1qabc',
      ]) {
        final link = IncomingPaymentLink.parse(raw);
        expect(link, isNotNull);
        for (final environment in NetworkEnv.values) {
          expect(link?.supports(environment), environment == network);
        }
      }
    }
  });

  group('existing recipient detector', () {
    setUpAll(BullSdk.init);
    final detector = DetectBitcoinStringUsecase();

    test('link intake refuses an ambiguous Liquid query before it becomes L-BTC', () async {
      const address = 'tex1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg38gxc8f';
      final ambiguous =
          'liquidtestnet:$address?label=fixture?assetid=${'0' * 64}&amount=0.0001';
      final link = IncomingPaymentLink.parse(ambiguous);
      final detected = link != null && link.supports(NetworkEnv.testnet)
          ? await detector.execute(
              data: link.input,
              environment: NetworkEnv.testnet,
            )
          : null;
      expect(
        detected,
        isNull,
        reason: 'An unchecked asset must never reach Send as L-BTC',
      );
    });

    test(
      'the real recipient detector preserves an escaped question mark',
      () async {
        const address = 'tex1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg38gxc8f';
        const raw = 'liquidtestnet:$address?label=Coffee%3F&amount=0.0001';
        final link = IncomingPaymentLink.parse(raw);
        expect(link?.input, raw);
        if (link == null) fail('Expected an admissible encoded query');
        expect(
          await detector.execute(
            data: link.input,
            environment: NetworkEnv.testnet,
          ),
          isA<Bip21PaymentRequest>()
              .having((request) => request.label, 'label', 'Coffee?')
              .having((request) => request.amountSat, 'amountSat', 10000),
        );
      },
    );

    for (final (scheme, network, address, asset) in [
      (
        'liquidnetwork',
        LiquidNetwork.mainnet,
        'lq1qq0r7uz2f8csrfnr2a4pseszaugm4fefuf6kr0sw0vpk4p5uvfe9yvtg8w8ayllvg7hd39dk6wsma6jvcwyd8sfyk485w25282',
        AssetConstants.lbtcMainnet,
      ),
      (
        'liquidtestnet',
        LiquidNetwork.testnet,
        'tex1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg38gxc8f',
        AssetConstants.lbtcTestnet,
      ),
    ]) {
      test(
        'accepts the $scheme L-BTC fixture and preserves its amount',
        () async {
          final link = IncomingPaymentLink.parse(
            '$scheme:$address?amount=0.0001&assetid=$asset',
          );
          if (link == null) fail('Expected an admissible Liquid URI');
          expect(link.supports(network.env), isTrue);
          final result = await detector.execute(
            data: link.input,
            environment: network.env,
          );
          expect(
            result,
            isA<Bip21PaymentRequest>()
                .having((request) => request.address, 'address', address)
                .having((request) => request.network, 'network', network)
                .having((request) => request.amountSat, 'amountSat', 10000),
          );
        },
      );
    }

    test(
      'recognizes a Lightning address transported with %40 locally',
      () async {
        final link = IncomingPaymentLink.parse('lightning:alice%40example.com');
        if (link == null) fail('Expected a Lightning address envelope');
        final result = await detector.execute(
          data: link.input,
          environment: NetworkEnv.testnet,
        );
        expect(
          result,
          isA<LnAddressPaymentRequest>().having(
            (request) => request.address,
            'address',
            'alice@example.com',
          ),
        );
      },
    );
  });
}
