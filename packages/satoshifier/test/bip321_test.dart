import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show AssetConstants;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:satoshifier/_test_value.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:satoshifier/satoshifier.dart';

// Address vectors published by Bark and by the Arkade SDK.
const _bark =
    'ark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mqkr4cf5';
const _barkTest =
    'tark1pwh9vsmezqqpharv69q4z8m6x364d5m5prnmcalcalq9pdmzw0y7mpveck4pcfhezqypczkrrj3lkx5ue4qrf4jc7ztpt9htdttmh2judhqnu7aue8p0y9mq47jn9z';
const _arkade =
    'ark1qq4hfssprtcgnjzf8qlw2f78yvjau5kldfugg29k34y7j96q2w4t4a2txlyp20rv4p9guj92z4marmcry9vsx0wh9arzzgqffzukjktleywukf';
const _arkadeTest =
    'tark1qqellv77udfmr20tun8dvju5vgudpf9vxe8jwhthrkn26fz96pawqfdy8nk05rsmrf8h94j26905e7n6sng8y059z8ykn2j5xcuw4xt846qj6x';
const _regtest = 'bcrt1qw508d6qejxtdg4y5r3zarvary0c5xw7kygt080';
const _taproot =
    'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0';

// 20,000 sats to a made-up node. Nothing can pay it.
const _invoice =
    'lnbc200000n1p4nswf6pp5xexrjkxn383ham8ptccfl6wk72sdmqz26d8ql553psnpn0qpgz8qsp5dk3ea9c58wprvx45shrxkxynhvza6x2y2wtz5y4c2r0cnv8pw8uqdqhw4h8qctev93xcefqw3jhxaqxqyz5vqcqzpg9qyqsgqjxfyk6hr68g5ah4phrvm7n2v6aqgr4q9cpgkrr3u2sajz2zsznfx4n7uz6zjqnpl2ysasn7fa525dcyppljyupw07hx74zflmmrhkxsq23zec5';

/// Payment links as BIP 321 defines them: https://bips.dev/321/
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(BullSdk.init);

  final legacy = TestValue.mainnetP2PKH;
  final segwit = TestValue.mainnetBech32;
  final testnet = TestValue.testnetBech32;
  final liquid = TestValue.liquidAddressMain;
  final lnAddress = TestValue.lnAddressLowercase;
  final lnurl = TestValue.lnurlLowercase;

  Future<Bip21> read(String link) async =>
      await Satoshifier.parse(link) as Bip21;

  void refuses(Iterable<String> links) {
    for (final link in links) {
      test('refuses $link', () async {
        expect(await Satoshifier.tryParse(link), isNull);
      });
    }
  }

  group('fields', () {
    test('names are read in any case', () async {
      final link = await read(
        'BITCOIN:${segwit.toUpperCase()}?AMOUNT=0.5&Label=Shop&MESSAGE=Hi&LIGHTNING=${_invoice.toUpperCase()}&ARK=${_bark.toUpperCase()}',
      );
      expect(link.address, segwit);
      expect(link.sats, 50000000);
      expect((link.label, link.message), ('Shop', 'Hi'));
      expect(link.lightning, _invoice);
      expect(link.ark.single.address, _bark);
    });

    test('an amount may leave out one side of the point', () async {
      expect((await read('bitcoin:$legacy?amount=.5')).sats, 50000000);
      expect((await read('bitcoin:$legacy?amount=50.')).sats, 5000000000);
    });

    test('a label may contain the separators of a link', () async {
      final link = await read('bitcoin:$legacy?label=a%3Db%26c?&amount=1');
      expect(link.label, 'a=b&c?');
      expect(link.sats, 100000000);
    });

    test('unknown and proof of payment fields are ignored', () async {
      for (final query in [
        'somethingyoudontunderstand=50&somethingelseyoudontget=999',
        'x=1&x=2',
        'flag',
        'pop=callbackuri%3abody%3fpop=',
        'sp=sp1qsilentpayment',
        'lno=lno1bogusoffer',
      ]) {
        expect((await read('bitcoin:$legacy?$query')).address, legacy);
      }
    });

    refuses([
      'bitcoin:$legacy?req-somethingyoudontunderstand=50',
      'bitcoin:$legacy?REQ-something',
      'bitcoin:$legacy?req-pop=https%3aevilwebsite.com',
      'bitcoin:$legacy?req-sp=sp1qsilentpayment',
      'bitcoin:$legacy?label=Luke-Jr&label=Matt',
      'bitcoin:$legacy?amount=42&amount=10',
      'bitcoin:$legacy?amount=42&AMOUNT=42',
      'bitcoin:$legacy?pop=callback%3a&pop=callback%3a',
      'bitcoin:$legacy?amount=50,000.00',
      'bitcoin:$legacy?label=%zz',
    ]);

    test('a supported field may be required', () async {
      expect((await read('bitcoin:$legacy?req-amount=1')).sats, 100000000);
    });
  });

  group('Payjoin', () {
    const fragment = 'RK1QWQT6-OH1QYP87-EX1AKRCY';

    test('the endpoint is repaired in the link that Payjoin reads', () async {
      for (final pj in [
        'https://payjo.in/M56PNQ%23$fragment',
        'https://payjo.in/M56PNQ#$fragment',
        'https://payjo.in/M56PNQ%23${fragment.toLowerCase()}',
      ]) {
        for (final field in ['pj', 'PJ', 'req-pj']) {
          final link = await read('bitcoin:$segwit?$field=$pj&LABEL=a+b');
          expect(link.pj, 'https://payjo.in/M56PNQ%23$fragment');
          expect(link.label, 'a b');
          expect(
            link.uri,
            'bitcoin:$segwit?pj=https%3A%2F%2Fpayjo.in%2FM56PNQ%23$fragment&label=a%20b',
          );
        }
      }
    });
  });

  group('address fields', () {
    test('the first address of bc or tb is used', () async {
      final main = await read('bitcoin:?bc=$segwit&bc=$_taproot&amount=1');
      expect((main.address, main.network), (segwit, Network.bitcoinMainnet));
      final test = await read('bitcoin:?tb=$testnet');
      expect((test.address, test.network), (testnet, Network.bitcoinTestnet));
      expect(
        (await read('bitcoin:?tb=$_regtest')).network,
        Network.bitcoinRegtest,
      );
    });

    test('the address of the body comes first', () async {
      final link = await read(
        'BITCOIN:${segwit.toUpperCase()}?BC=${_taproot.toUpperCase()}',
      );
      expect(link.address, segwit);
    });

    refuses([
      'bitcoin:?bc=$testnet',
      'bitcoin:?tb=$segwit',
      'bitcoin:$segwit?bc=$testnet',
      'bitcoin:',
      'bitcoin:?amount=1',
      'bitcoin:?sp=sp1qsilentpayment',
      'bitcoin:?lno=lno1bogusoffer',
      'bitcoin:?lightning=lnbc420bogusinvoice',
    ]);
  });

  group('Lightning without an address', () {
    test('an invoice, LNURL or Lightning address is the payment', () async {
      for (final link in [
        'bitcoin:?lightning=$_invoice',
        'BITCOIN:?LIGHTNING=${_invoice.toUpperCase()}',
        'bitcoin:?lightning=unreadable&lightning=$_invoice',
        'bitcoin:?amount=0.0002&lightning=$_invoice',
      ]) {
        final request = await PaymentRequest.parse(link);
        expect((request as Bolt11PaymentRequest).invoice, _invoice);
      }
      for (final (value, address) in [
        (lnurl, lnurl),
        (lnAddress, lnAddress),
        (lnAddress.replaceFirst('@', '%40'), lnAddress),
      ]) {
        expect(
          await PaymentRequest.parse('bitcoin:?lightning=$value'),
          PaymentRequest.lnAddress(address: address),
        );
      }
    });

    test('an invoice for another amount than the link is refused', () async {
      await expectLater(
        PaymentRequest.parse('bitcoin:?amount=0.5&lightning=$_invoice'),
        throwsA('Invalid payment request'),
      );
    });
  });

  group('Ark', () {
    test('an address tells its protocol and network', () async {
      for (final (address, protocol, isTestnet) in [
        (_bark, ArkProtocol.bark, false),
        (_barkTest, ArkProtocol.bark, true),
        (_arkade, ArkProtocol.arkade, false),
        (_arkadeTest, ArkProtocol.arkade, true),
      ]) {
        final expected = Satoshifier.arkAddress(
          address: address,
          protocol: protocol,
          isTestnet: isTestnet,
        );
        expect(await Satoshifier.parse(address), expected);
        expect(await Satoshifier.parse(address.toUpperCase()), expected);
        expect((await read('bitcoin:?ark=$address')).ark, [expected]);
      }
    });

    test('a Scuttle or Bark link', () async {
      final main = await read(
        'bitcoin:$segwit?amount=0.0002&lightning=$_invoice&ark=$_bark',
      );
      expect(main.address, segwit);
      expect(main.lightning, _invoice);
      expect(main.ark.single.protocol, ArkProtocol.bark);
      // Test networks carry the address in tb.
      final test = await read('bitcoin:?tb=$testnet&ark=$_barkTest');
      expect(test.address, testnet);
      expect(test.ark.single.address, _barkTest);
    });

    test('an Arkade link', () async {
      final link = await read(
        'bitcoin:$testnet?ark=$_arkadeTest&lightning=$lnAddress&amount=0.0002',
      );
      expect(link.address, testnet);
      expect(link.lightning, lnAddress);
      expect(link.ark.single.protocol, ArkProtocol.arkade);
      expect(link.sats, 20000);
    });

    test('an unreadable Ark address leaves the rest of the link', () async {
      final link = await read(
        'bitcoin:$segwit?ark=${_bark.substring(0, _bark.length - 1)}q',
      );
      expect(link.address, segwit);
      expect(link.ark, isEmpty);
    });

    test('a link that only Ark can pay is not a payment request yet', () async {
      for (final address in [_bark, _arkade]) {
        await expectLater(
          PaymentRequest.parse('bitcoin:?ark=$address'),
          throwsA('Invalid payment request'),
        );
      }
    });
  });

  group('assets', () {
    test('a Liquid link may name its own bitcoin', () async {
      const asset = AssetConstants.lbtcMainnet;
      for (final id in [asset, asset.toUpperCase()]) {
        final link = await read(
          'liquidnetwork:$liquid?amount=0.0001&assetid=$id',
        );
        expect(link.sats, 10000);
      }
    });

    // The amount counts the other asset: 5 would read as five bitcoin.
    refuses([
      'bitcoin:?ark=$_arkade&assetid=${'ab' * 34}&amount=5',
      'bitcoin:$segwit?assetid=${AssetConstants.lbtcMainnet}&amount=5',
      'liquidnetwork:$liquid?assetid=${'ce' * 32}&amount=5',
      'liquidnetwork:$liquid?assetid=${AssetConstants.lbtcTestnet}&amount=5',
    ]);
  });
}
