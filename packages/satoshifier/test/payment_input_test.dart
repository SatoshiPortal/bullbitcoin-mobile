import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:satoshifier/_test_value.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:satoshifier/satoshifier.dart' hide Network;

// Invoices of a made-up node: 20,000 sats, 20,000.5 sats, no amount, testnet and regtest. Nothing can pay them.
const _invoice =
    'lnbc200000n1p4nswf6pp5xexrjkxn383ham8ptccfl6wk72sdmqz26d8ql553psnpn0qpgz8qsp5dk3ea9c58wprvx45shrxkxynhvza6x2y2wtz5y4c2r0cnv8pw8uqdqhw4h8qctev93xcefqw3jhxaqxqyz5vqcqzpg9qyqsgqjxfyk6hr68g5ah4phrvm7n2v6aqgr4q9cpgkrr3u2sajz2zsznfx4n7uz6zjqnpl2ysasn7fa525dcyppljyupw07hx74zflmmrhkxsq23zec5';
const _fraction =
    'lnbc200005n1p4nswf6pp5x0m32ltqf4n2mxznth2urcns24seyp0eq0ct4hsvxrw9z4sry0rssp5eqqa9lu6xlkprhsmzfcgh3yz6wgyeje3jue0fhtx495z80natxgsdqhw4h8qctev93xcefqw3jhxaqxqyz5vqcqzpg9qyqsgqd5l2s5e2c9c9qsarxg4adl97yaknj5rdh8rg2suslss2g97dx7wh3junq436uxwwsagx3l4puzp8rcpzduk43j8v2evp6qmuvudqvxqpqse8ag';
const _noAmount =
    'lnbc1p4nswfmpp54n7z9fcfv3slva5x45et9ekz982n5tl88mvl30eky5nvydauhndssp57rnz2cxjk0sugs6w5j9ua3cklgju2fqf4kxqgeaywrrwps7lcmtsdqhw4h8qctev93xcefqw3jhxaqxqyz5vqcqzpg9qyqsgqkptqskyxpvgzq9c7ccqashzjr2laujkaqk7r9sagmtwpeqezldgxlcn3kvpzhxpa3wzaa8lcvw2szktapvpf2jxuc8lcv0gmfetv3vsppz8qme';
const _testnetInvoice =
    'lntb200000n1p4nswfmpp5se8jlwaqft8fhamfrgsgn2su0npjrnfjkmprhxrhq2f4ewxheavqsp5nxw6qrzrp02r5qau44m4fdlkvmhqjp3gghn62pcghnemlah8d0jsdqhw4h8qctev93xcefqw3jhxaqxqyz5vqcqzpg9qyqsgq0h0qr0duafyex6fwgg6z25qjhrmdt0ysd3puj2j2rahzkmw2z3yn7yqjyfqshaa48qx7nhnecueyas373j7ek3n8xzkaujujr3605cgqg6uaam';
const _regtestInvoice =
    'lnbcrt200000n1p4nswfmpp58cg5kc03u2at935sercm4nswwq2jdna058y98g4t5amsnwghslpqsp5zuwhvgvctgxm9wuzk0hpjdmhtuwfzsple6u2m63q5wszs427tcxsdqhw4h8qctev93xcefqw3jhxaqxqyz5vqcqzpg9qyqsgquv8myuwudty24wxq5ks54h7337f49ewzv49dnap80kzyy4um2j59yus03s43g6er63vqr5wc4cd23cekvytcprtru4z6wvk434pplrsqyx646u';
const _liquidTestnet =
    'tlq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0w78z5h5l8mzyz';
const _liquidRegtest =
    'el1qqfumuen7l8wthtz45p3ftn58pvrs9xlumvkuu2xet8egzkcklqtesg3zyg3zyg3zyg3zyg3zyg3zyg3zyg3zyqsscuw9qrf4q';
const _bitcoinRegtest = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';

/// The ways a payment is pasted or scanned, read as every form of the app reads them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);

  final bech32 = TestValue.mainnetBech32;
  final liquid = TestValue.liquidAddressMain;
  final lnAddress = TestValue.lnAddressLowercase;
  final lnurl = TestValue.lnurlLowercase;

  void accepts(Map<String, PaymentRequest> inputs) => inputs.forEach(
    (input, expected) => test('reads $input', () async {
      expect(await PaymentRequest.parse(input), expected);
    }),
  );

  void refuses(Iterable<String> inputs) {
    for (final input in inputs) {
      test('refuses $input', () async {
        await expectLater(
          PaymentRequest.parse(input),
          throwsA('Invalid payment request'),
        );
      });
    }
  }

  PaymentRequest bitcoin(String address, {bool isTestnet = false}) =>
      PaymentRequest.bitcoin(address: address, isTestnet: isTestnet);

  group('addresses', () {
    const taproot =
        'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0';
    accepts({
      bech32: bitcoin(bech32),
      bech32.toUpperCase(): bitcoin(bech32),
      ' $bech32\n': bitcoin(bech32),
      taproot: bitcoin(taproot),
      TestValue.mainnetP2PKH: bitcoin(TestValue.mainnetP2PKH),
      TestValue.mainnetP2SH: bitcoin(TestValue.mainnetP2SH),
      TestValue.testnetBech32: bitcoin(
        TestValue.testnetBech32,
        isTestnet: true,
      ),
      TestValue.testnetP2PKH: bitcoin(TestValue.testnetP2PKH, isTestnet: true),
      TestValue.testnetP2SH: bitcoin(TestValue.testnetP2SH, isTestnet: true),
      liquid: PaymentRequest.liquid(address: liquid, isTestnet: false),
      liquid.toUpperCase(): PaymentRequest.liquid(
        address: liquid,
        isTestnet: false,
      ),
      TestValue.liquidCompatible: PaymentRequest.liquid(
        address: TestValue.liquidCompatible,
        isTestnet: false,
      ),
      _liquidTestnet: const PaymentRequest.liquid(
        address: _liquidTestnet,
        isTestnet: true,
      ),
    });
  });

  group('links', () {
    PaymentRequest link(String uri, {int? sats, String label = ''}) =>
        PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: uri,
          address: bech32,
          amountSat: sats,
          label: label,
        );

    for (final uri in [
      'bitcoin:$bech32',
      'Bitcoin:$bech32',
      'BITCOIN:${bech32.toUpperCase()}',
    ]) {
      accepts({uri: link(uri)});
    }
    final labelled = 'bitcoin:$bech32?amount=0.0001&label=x';
    accepts({labelled: link(labelled, sats: 10000, label: 'x')});

    test('an uppercase QR code keeps its amount', () async {
      final request = await PaymentRequest.parse(
        'BITCOIN:${bech32.toUpperCase()}?AMOUNT=0.0001',
      );
      expect(request.amountSat, 10000);
    });

    test('a link without a real amount has none', () async {
      for (final query in ['', '?amount=', '?amount=0']) {
        final request = await PaymentRequest.parse('bitcoin:$bech32$query');
        expect(request.amountSat, isNull, reason: query);
      }
    });

    test('a link names its network', () async {
      final networks = {
        'bitcoin:${TestValue.testnetBech32}': BitcoinNetwork.testnet,
        'liquidnetwork:$liquid': LiquidNetwork.mainnet,
        'LIQUIDNETWORK:$liquid': LiquidNetwork.mainnet,
        'liquid:$liquid': LiquidNetwork.mainnet,
        'liquidtestnet:$_liquidTestnet': LiquidNetwork.testnet,
      };
      for (final MapEntry(key: input, value: network) in networks.entries) {
        final request = await PaymentRequest.parse(input);
        expect((request as Bip21PaymentRequest).network, network);
      }
    });

    test('labels lose control characters and stop at 256', () async {
      final request = await PaymentRequest.parse(
        'bitcoin:$bech32?label=a%00b%1Bc&message=${'x' * 400}',
      );
      request as Bip21PaymentRequest;
      expect(request.label, 'abc');
      expect(request.message, hasLength(256));
    });

    test('a Payjoin link keeps its endpoint and adds nothing', () async {
      for (final scheme in [
        'bitcoin:$bech32',
        'BITCOIN:${bech32.toUpperCase()}',
      ]) {
        final uri = TestValue.payjoinWithPercentEncoding.replaceFirst(
          'bitcoin:$bech32',
          scheme,
        );
        final request = await PaymentRequest.parse(uri);
        request as Bip21PaymentRequest;
        expect(Uri.decodeFull(request.uri), Uri.decodeFull(uri));
        expect(request.pj, startsWith('HTTPS://PAYJO.IN/M56PNQKGRMJVQ%23RK1'));
      }
      final plain = await PaymentRequest.parse('bitcoin:$bech32');
      expect((plain as Bip21PaymentRequest).uri, 'bitcoin:$bech32');
    });

    refuses([
      'bitcoin:$liquid',
      'liquidnetwork:$_liquidTestnet',
      'liquidtestnet:$liquid',
      'bitcoin:not-an-address?label=pay%20alice@example.com',
      'bitcoin:alice@example.com',
      for (final amount in ['-1', '1e-8', '0.123456789', '21000001', 'abc'])
        'bitcoin:$bech32?amount=$amount',
    ]);
  });

  group('Lightning', () {
    for (final scheme in ['', 'lightning:', 'LIGHTNING:', 'Lightning:']) {
      for (final invoice in [_invoice, _invoice.toUpperCase()]) {
        test('reads an invoice as $scheme${invoice.substring(0, 4)}', () async {
          final request = await PaymentRequest.parse('$scheme$invoice');
          request as Bolt11PaymentRequest;
          expect(request.invoice, _invoice);
          expect(request.amountSat, 20000);
          expect(request.isTestnet, isFalse);
        });
      }
      accepts({
        '$scheme$lnAddress': PaymentRequest.lnAddress(address: lnAddress),
        '$scheme${lnAddress.replaceFirst('@', '%40')}':
            PaymentRequest.lnAddress(address: lnAddress),
        '$scheme$lnurl': PaymentRequest.lnAddress(address: lnurl),
      });
    }

    test('an invoice keeps its exact amount and its network', () async {
      Future<Bolt11> read(String input) async =>
          await Satoshifier.parse(input) as Bolt11;
      expect((await read(_noAmount)).sats, 0);
      expect((await read(_fraction)).msats, 20000500);
      expect((await read(_testnetInvoice)).isTestnet, isTrue);
      expect((await read(_regtestInvoice)).isTestnet, isTrue);
    });

    refuses([
      'lightning:lightning:$_invoice',
      'lightning:$bech32',
      '${_invoice.substring(0, 60)}${_invoice[60] == 'q' ? 'p' : 'q'}${_invoice.substring(61)}',
      'mailto:$lnAddress',
      'pay me at $lnAddress',
      'a@b',
    ]);
  });

  group('not a payment', () {
    refuses([
      // The caller validates these against its own environment.
      _bitcoinRegtest,
      'bitcoin:$_bitcoinRegtest',
      _liquidRegtest,
      '${bech32.substring(0, 20)}${bech32[20] == 'q' ? 'p' : 'q'}${bech32.substring(21)}',
      TestValue.xpub,
      TestValue.zpub,
      TestValue.descriptorP2wpkhBip84,
      List.filled(12, 'abandon').join(' '),
      'https://example.com',
      '12345',
      '',
    ]);
  });
}
