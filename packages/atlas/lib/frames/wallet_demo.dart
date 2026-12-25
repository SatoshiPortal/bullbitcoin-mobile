import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatCurrency;
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:overview_pages/overview_pages.dart';
import 'package:primitives/primitives.dart'
    show ConvertAmount, FormatAmount, Outpoint;

typedef DemoWallet = ({
  String id,
  String title,
  String description,
  int sats,
  bool liquid,
  bool watchOnly,
});

const _watchOnlyFixture = ('atlas-cold', 'Cold storage', 42000);

final demoWallets = localizedDemoWallets(
  lookupOverviewLocalizations(const Locale('en')),
);

List<DemoWallet> localizedDemoWallets(OverviewLocalizations copy) => [
  (
    id: demoBitcoinWalletId,
    title: copy.globalDefaultBitcoinWalletLabel,
    description: copy.walletTypeBitcoinNetwork,
    sats: 1248000,
    liquid: false,
    watchOnly: false,
  ),
  (
    id: demoLiquidWalletId,
    title: copy.globalDefaultLiquidWalletLabel,
    description: copy.walletTypeLiquidAndLightning,
    sats: 375000,
    liquid: true,
    watchOnly: false,
  ),
  (
    id: _watchOnlyFixture.$1,
    title: _watchOnlyFixture.$2,
    description: copy.walletTypeWatchOnly,
    sats: _watchOnlyFixture.$3,
    liquid: false,
    watchOnly: true,
  ),
];

const demoWalletTotalSats = 1665000;

int demoFrozenBalance(String? walletId, bool Function(String coinId) frozen) =>
    switch (walletId) {
      demoBitcoinWalletId => switch ((
        frozen('sample-savings'),
        frozen('sample-change'),
        frozen('sample-reserve'),
      )) {
        (true, true, true) => 1248000,
        (true, true, false) => 1230000,
        (true, false, true) => 1196000,
        (false, true, true) => 70000,
        (true, false, false) => 1178000,
        (false, true, false) => 52000,
        (false, false, true) => 18000,
        _ => 0,
      },
      demoColdWalletId => frozen('sample-cold') ? 42000 : 0,
      demoLiquidWalletId => frozen('sample-liquid') ? 375000 : 0,
      demoSavingsWalletId => switch ((
        frozen('sample-imported'),
        frozen('sample-imported-change'),
      )) {
        (true, true) => 146000,
        (true, false) => 125000,
        (false, true) => 21000,
        _ => 0,
      },
      _ => 0,
    };

DemoWallet? demoWallet(String? id) =>
    demoWallets.where((wallet) => wallet.id == id).firstOrNull;

typedef DemoCoin = ({
  String id,
  Outpoint outpoint,
  int sats,
  String address,
  String label,
  int depth,
  bool isReceive,
});

const demoBitcoinWalletId = 'atlas-btc';
const demoLiquidWalletId = 'atlas-lbtc';
const demoColdWalletId = 'atlas-cold';
const demoSavingsWalletId = 'atlas-savings';

// These display-only mainnet-shaped addresses have invalid checksums.
const demoBitcoinSavingsAddress = 'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4fq';

const _coinLabels = (
  'Savings',
  'Change',
  'Reserve',
  'Cold storage',
  'Instant payments',
);

final demoCoins = <String, List<DemoCoin>>{
  demoBitcoinWalletId: [
    (
      id: 'sample-savings',
      outpoint: (
        txId:
            '73616d706c652d736176696e6773000000000000000000000000000000000000',
        vout: 0,
      ),
      sats: 1178000,
      address: demoBitcoinSavingsAddress,
      label: _coinLabels.$1,
      depth: 12,
      isReceive: true,
    ),
    (
      id: 'sample-change',
      outpoint: (
        txId:
            '73616d706c652d6368616e676500000000000000000000000000000000000000',
        vout: 0,
      ),
      sats: 52000,
      address: 'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswq',
      label: _coinLabels.$2,
      depth: 0,
      isReceive: false,
    ),
    (
      id: 'sample-reserve',
      outpoint: (
        txId:
            '73616d706c652d72657365727665000000000000000000000000000000000000',
        vout: 0,
      ),
      sats: 18000,
      address: 'bc1qqgpqyqszqgpqyqszqgpqyqszqgpqyqsz4deszq',
      label: _coinLabels.$3,
      depth: 6,
      isReceive: true,
    ),
  ],
  demoColdWalletId: [
    (
      id: 'sample-cold',
      outpoint: (
        txId:
            '73616d706c652d636f6c64000000000000000000000000000000000000000000',
        vout: 0,
      ),
      sats: 42000,
      address: 'bc1qqvpsxqcrqvpsxqcrqvpsxqcrqvpsxqcr5ac3gq',
      label: _coinLabels.$4,
      depth: 36,
      isReceive: true,
    ),
  ],
  demoLiquidWalletId: [
    (
      id: 'sample-liquid',
      outpoint: (
        txId:
            '73616d706c652d6c697175696400000000000000000000000000000000000000',
        vout: 0,
      ),
      sats: 375000,
      address: 'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2q',
      label: _coinLabels.$5,
      depth: 28,
      isReceive: true,
    ),
  ],
  demoSavingsWalletId: [
    (
      id: 'sample-imported',
      outpoint: (
        txId:
            '73616d706c652d696d706f727465640000000000000000000000000000000000',
        vout: 0,
      ),
      sats: 125000,
      address: 'bc1qpqyqszqgpqyqszqgpqyqszqgpqyqszqg23t9qq',
      label: _coinLabels.$1,
      depth: 10,
      isReceive: true,
    ),
    (
      id: 'sample-imported-change',
      outpoint: (
        txId:
            '73616d706c652d696d706f727465642d6368616e676500000000000000000000',
        vout: 0,
      ),
      sats: 21000,
      address: 'bc1qpyysjzgfpyysjzgfpyysjzgfpyysjzgftp2y2q',
      label: _coinLabels.$2,
      depth: 3,
      isReceive: false,
    ),
  ],
};

typedef DemoAddress = ({String value, int sats, bool used});

List<DemoAddress> demoAddresses(String? walletId, {required bool receive}) {
  return [
    for (final coin in demoCoins[walletId] ?? const <DemoCoin>[])
      if (coin.isReceive == receive)
        (value: coin.address, sats: coin.sats, used: true),
    if (receive)
      for (final value in switch (walletId) {
        demoBitcoinWalletId => const [
          'bc1qqszqgpqyqszqgpqyqszqgpqyqszqgpqy5dl50q',
          'bc1qq5zs2pg9q5zs2pg9q5zs2pg9q5zs2pg94a749q',
        ],
        demoSavingsWalletId => const [
          'bc1qpg9q5zs2pg9q5zs2pg9q5zs2pg9q5zs269vppq',
        ],
        demoColdWalletId => const [
          'bc1qqurswpc8qurswpc8qurswpc8qurswpc89fe3yq',
          'bc1qpv9skzctpv9skzctpv9skzctpv9skzctm4dqtq',
        ],
        demoLiquidWalletId => const [
          'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2p',
          'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2r',
        ],
        _ => const <String>[],
      })
        (value: value, sats: 0, used: false),
  ];
}

const _currencies = [
  ('USD', '🇺🇸'),
  ('CAD', '🇨🇦'),
  ('MXN', '🇲🇽'),
  ('CRC', '🇨🇷'),
  ('EUR', '🇪🇺'),
  ('ARS', '🇦🇷'),
  ('COP', '🇨🇴'),
];

final demoWalletCurrencies = <WalletFiatCurrency>[
  for (final (code, flag) in _currencies)
    (code: code, label: [flag, code].join(' ')),
];

/// Illustrative fiat per BTC; the selected quote is shared across all balances.
double demoWalletPrice(String currency) => switch (currency) {
  'CAD' => 125000,
  'MXN' => 1650000,
  'CRC' => 47000000,
  'EUR' => 85000,
  'ARS' => 128000000,
  'COP' => 365000000,
  _ => 92000,
};

String demoWalletQuote(int sats, String currency) {
  final rate = demoWalletPrice(currency);
  return FormatAmount.fiat(
    ConvertAmount.satsToFiat(sats, rate),
    currency,
  ).replaceFirst(RegExp(r'\.00 (?=[A-Z]{3}$)'), ' ');
}

String demoWalletQuoteAmount(int sats, String currency) => FormatAmount.fiat(
  ConvertAmount.satsToFiat(sats, demoWalletPrice(currency)),
  '',
).trim();
