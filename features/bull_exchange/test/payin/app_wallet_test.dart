import 'package:bull_exchange/src/payin/app_wallet.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_test/flutter_test.dart';

AppWallet _wallet(
  String id,
  BtcNetwork rail,
  int? sats, {
  bool isDefault = false,
}) => AppWallet(
  walletId: id,
  rail: rail,
  isDefault: isDefault,
  balanceSats: sats,
);

void main() {
  String? covering(List<AppWallet> wallets, int sats) =>
      wallets.covering(sats)?.walletId;

  test('Liquid before Bitcoin, the setup wallet first on each', () {
    final wallets = [
      _wallet('bitcoin', BtcNetwork.bitcoin, 5000),
      _wallet('bitcoin-setup', BtcNetwork.bitcoin, 4000, isDefault: true),
      _wallet('liquid', BtcNetwork.liquid, 3000),
      _wallet('liquid-setup', BtcNetwork.liquid, 2000, isDefault: true),
    ];
    expect(covering(wallets, 0), 'liquid-setup');
    expect(covering(wallets, 1999), 'liquid-setup');
    // The whole balance leaves nothing for a fee.
    expect(covering(wallets, 2000), 'liquid');
    expect(covering(wallets, 3000), 'bitcoin-setup');
    expect(covering(wallets, 4000), 'bitcoin');
    expect(covering(wallets, 5000), isNull);
  });

  test('an empty wallet, or one not read, covers nothing', () {
    expect(
      covering([
        _wallet('unread', BtcNetwork.liquid, null, isDefault: true),
        _wallet('empty', BtcNetwork.liquid, 0),
        _wallet('bitcoin', BtcNetwork.bitcoin, 1),
      ], 0),
      'bitcoin',
    );
  });

  test('the flow opens on the wallet that holds something', () {
    final liquid = _wallet('l', BtcNetwork.liquid, 0, isDefault: true);
    final bitcoin = _wallet('b', BtcNetwork.bitcoin, 1);
    final unread = _wallet('b', BtcNetwork.bitcoin, null);
    expect([bitcoin, liquid].initialSource, bitcoin.source);
    // Nothing to choose by: the Liquid setup wallet, else the first.
    expect([unread, liquid].initialSource, liquid.source);
    expect([unread].initialSource, unread.source);
    expect(<AppWallet>[].initialSource, isNull);
    // Two Liquid setup wallets conflict: the user picks.
    expect([liquid, liquid, bitcoin].initialSource, isNull);
  });

  group('the source for an amount', () {
    final liquid = _wallet('l', BtcNetwork.liquid, 100, isDefault: true);
    final bitcoin = _wallet('b', BtcNetwork.bitcoin, 100000000);
    final wallets = [bitcoin, liquid];
    PayinSource? sourceFor(
      String text, {
      AmountUnit unit = AmountUnit.fiat,
      RateQuote quote = const RateLoading(ExchangeCatalog.cad),
      required PayinSource? current,
    }) => wallets.sourceFor(
      AmountEditing(
        draft: AmountDraft(market: ExchangeCatalog.cad, text: text, unit: unit),
        quote: quote,
        context: const AmountContext(kycGroups: {}, balances: {}),
      ),
      current: current,
      picked: false,
    );

    test('fiat waits for its rate, bitcoin does not', () {
      expect(sourceFor('10', current: liquid.source), liquid.source);
      expect(
        sourceFor(
          '10',
          quote: const RateReady(MarketRate(ExchangeCatalog.cad, 50000)),
          current: liquid.source,
        ),
        bitcoin.source,
      );
      expect(
        sourceFor('0.1', unit: AmountUnit.bitcoin, current: liquid.source),
        bitcoin.source,
      );
    });

    test('an unfinished amount changes nothing', () {
      expect(sourceFor('10.', current: bitcoin.source), bitcoin.source);
    });

    test('a flow opened without a source waits for the user', () {
      expect(sourceFor('', current: null), isNull);
    });
  });
}
