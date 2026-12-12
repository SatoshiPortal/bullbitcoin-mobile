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
  test('SP identity folds only Bech32 Bitcoin body case', () {
    const sp = 'tsp1qqexample';
    SilentPaymentLink? parse(String body) =>
        IncomingPaymentLink.parse('bitcoin:$body?sp=$sp')?.silentPayment;
    for (final prefix in ['bc1', 'tb1', 'bcrt1']) {
      final lower = '${prefix}qexample';
      final upper = lower.toUpperCase();
      expect(parse(upper)?.bitcoinAddress, upper);
      expect(parse(lower)?.bitcoinAddress, lower);
      expect(parse(upper)?.identity, parse(lower)?.identity);
    }
    expect(
      parse('1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa')?.identity,
      isNot(parse('1a1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa')?.identity),
    );
  });

  test('SP rejects duplicate BIP321 message and proof-of-payment keys', () {
    const base = 'bitcoin:?sp=tsp1qqexample';
    for (final query in ['message=x&MESSAGE=y', 'pop=x&%50OP=y']) {
      expect(IncomingPaymentLink.parse('$base&$query'), isNull);
    }
    expect(
      IncomingPaymentLink.parse('$base&message=x&pop=app%3A&x=a&X=b'),
      isNotNull,
    );
  });

  test('SP query decodes literal plus without changing encoded values', () {
    const base = 'bitcoin:?%53P=%74sp1qqexample';
    for (final (input, expected) in [
      ('A+B', 'A+B'),
      ('A%2BB', 'A+B'),
      ('A%20B', 'A B'),
    ]) {
      expect(
        IncomingPaymentLink.parse('$base&%4CABEL=$input')?.silentPayment?.label,
        expected,
      );
    }
    for (final query in ['label=%FF', 'label=%2', 'label=A+B&%4CABEL=A%20B']) {
      expect(IncomingPaymentLink.parse('$base&$query'), isNull);
    }
  });

  const sp = 'sp1qqexample';
  const tsp = 'tsp1qqexample';
  const sprt = 'sprt1qqexample';

  test('accepts optional Bitcoin body and case-insensitive SP keys', () {
    expect(IncomingPaymentLink.parse('BiTcOiN:?SP=$sp'), isNotNull);
    expect(
      IncomingPaymentLink.parse('bitcoin:?TSP=$tsp&other=a&OTHER=b'),
      isNotNull,
    );
    expect(IncomingPaymentLink.parse('bitcoin:?sp=$tsp'), isNotNull);
  });

  for (final (parameter, address, network) in [
    ('sp', sp, NetworkEnv.mainnet),
    ('sp', tsp, NetworkEnv.testnet),
    ('tsp', tsp, NetworkEnv.testnet),
    ('sp', sprt, NetworkEnv.regtest),
    ('SP', sprt.toUpperCase(), NetworkEnv.regtest),
  ]) {
    test(
      'SP envelope $parameter with ${network.name} supports only its network',
      () {
        final link = IncomingPaymentLink.parse('bitcoin:?$parameter=$address');
        expect(link?.silentPayment?.address, address);
        expect(link?.silentPayment?.network, network);
        for (final environment in NetworkEnv.values) {
          expect(link?.supports(environment), environment == network);
        }
      },
    );
  }

  test('rejects ambiguous or unsupported SP envelopes', () {
    for (final query in [
      'tsp=$sp',
      'tsp=$sprt',
      'sprt=$sprt',
      '%53PRT=$sprt&sp=$sprt',
      'sp=$sprt&tsp=$tsp',
      'sp=$sprt&SP=$sprt',
      'sp=$sprt&lightning=',
      'sp=$tsp&tsp=$tsp',
      'sp=$tsp&SP=$tsp',
      'sp=$tsp&lightning=',
      'sp=$tsp&ARK=',
      'sp=$tsp&tark=unreadable',
      'sp=$tsp&req-unknown=x',
      'sp=$tsp&amount=.1',
      'sp=$tsp&amount=1.',
      'sp=$tsp&amount=0',
      'sp=$tsp&amount=0.000000001',
      'sp=$tsp&amount=21000000.00000001',
      'sp=$tsp&amount=999999999999999999999',
      'sp=$tsp&label=x&LABEL=y',
    ]) {
      expect(IncomingPaymentLink.parse('bitcoin:tb1qabc?$query'), isNull);
    }
  });

  test('SP permits literal question marks in unknown query fields only', () {
    for (final other in ['a?b', 'a%3Fb']) {
      expect(
        IncomingPaymentLink.parse('bitcoin:?sp=$tsp&other=$other&other=c')
            ?.silentPayment
            ?.address,
        tsp,
      );
    }
    expect(IncomingPaymentLink.parse('bitcoin:tb1qabc?other=a?b'), isNull);
    expect(IncomingPaymentLink.parse('bitcoin:?sp=$tsp?other=z'), isNull);
  });

  test(
    'SP preserves values, enforces the applied network and parses exact sats',
    () {
      for (final (amount, expected) in [
        ('', null),
        ('&AmOuNt=0.00000001', 1),
        ('&amount=0.00012345', 12345),
        ('&amount=21000000', 2100000000000000),
      ]) {
        final parsed = IncomingPaymentLink.parse(
          'BITCOIN:?%73p=${tsp.toUpperCase()}$amount&LABEL=MiXeD',
        );
        expect(parsed?.silentPayment?.address, tsp.toUpperCase());
        expect(parsed?.silentPayment?.amountSat, expected);
        expect(parsed?.silentPayment?.label, 'MiXeD');
        expect(parsed?.supports(NetworkEnv.testnet), isTrue);
        expect(parsed?.supports(NetworkEnv.mainnet), isFalse);
        expect(parsed?.supports(NetworkEnv.regtest), isFalse);
      }
      expect(
        IncomingPaymentLink.parse('bitcoin:?sp=$sp')
            ?.supports(NetworkEnv.mainnet),
        isTrue,
      );
      expect(IncomingPaymentLink.parse('sp:$sp'), isNull);
      expect(IncomingPaymentLink.parse('ark:example'), isNull);
      expect(IncomingPaymentLink.parse('bitcoin:?sp=$sp&label=%FF'), isNull);
    },
  );

  test('normalizes the scheme and Lightning address separator', () {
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

  test('ordinary query canonicalizes only recognized key names', () {
    const raw = 'bitcoin:TB1QABC?%4CABEL=A+B%2B%20%3F=Z&&MESSAGE=&PJOS&X%2DTag';
    const canonical =
        'bitcoin:TB1QABC?label=A+B%2B%20%3F=Z&&message=&pjos&X%2DTag';
    final link = IncomingPaymentLink.parse(raw);
    expect(link?.input, canonical);
    expect(link?.identity, IncomingPaymentLink.parse(canonical)?.identity);
    expect(
      IncomingPaymentLink.parse(raw.replaceFirst('A+B', 'A%20B'))?.identity,
      isNot(link?.identity),
    );
    expect(
      IncomingPaymentLink.parse('bitcoin:TB1QABC')?.input,
      'bitcoin:TB1QABC',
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

    test('preserves an uppercase BIP21 amount on regtest', () async {
      const address = 'bcrt1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3lgth6c';
      final link = IncomingPaymentLink.parse(
        'bitcoin:$address?AMOUNT=0.00012345',
      );
      if (link == null) fail('Expected an admissible Bitcoin URI');
      expect(link.supports(NetworkEnv.regtest), isTrue);

      final result = await detector.execute(
        data: link.input,
        environment: NetworkEnv.regtest,
      );
      expect(
        result,
        isA<Bip21PaymentRequest>()
            .having((request) => request.address, 'address', address)
            .having((request) => request.amountSat, 'amountSat', 12345),
      );
    });

    test(
      'regtest still rejects unsupported and imprecise parameters',
      () async {
        const address = 'bcrt1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3lgth6c';
        for (final query in [
          'PJOS=0',
          'LIGHTNING=lnbcrt1qabc',
          'AMOUNT=0.000000001',
        ]) {
          final link = IncomingPaymentLink.parse('bitcoin:$address?$query');
          if (link == null) fail('Expected an admissible Bitcoin URI');
          expect(link.supports(NetworkEnv.regtest), isTrue);
          await expectLater(
            detector.execute(data: link.input, environment: NetworkEnv.regtest),
            throwsFormatException,
          );
        }
      },
    );

    test(
      'ordinary Bitcoin metadata reaches the detector for key aliases',
      () async {
        const address = 'tb1qzyg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3apj6d3';
        const base = 'bitcoin:$address?amount=0.0001';
        const mixed =
            '$base&LABEL=Coffee%2BTea&%4dESSAGE=A+B&LIGHTNING=lntb1qabc'
            '&PJ=https%3A%2F%2Fexample.invalid%2FPay&PJOS=0';
        final link = IncomingPaymentLink.parse(mixed);
        if (link == null) fail('Expected an admissible Bitcoin URI');
        expect(link.supports(NetworkEnv.testnet), isTrue);
        expect(
          await detector.execute(
            data: link.input,
            environment: NetworkEnv.testnet,
          ),
          isA<Bip21PaymentRequest>()
              .having((request) => request.amountSat, 'amountSat', 10000)
              .having((request) => request.label, 'label', 'Coffee+Tea')
              .having((request) => request.message, 'message', 'A B')
              .having((request) => request.lightning, 'lightning', 'lntb1qabc')
              .having(
                (request) => request.pj,
                'pj',
                'https://example.invalid/Pay',
              )
              .having((request) => request.pjos, 'pjos', '0'),
        );
      },
    );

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
            '$scheme:$address?AMOUNT=0.0001&ASSETID=$asset',
          );
          if (link == null) fail('Expected an admissible Liquid URI');
          expect(link.assetId, asset);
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
