import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatCurrency;
import 'package:primitives/primitives.dart' show FormatAmount, Outpoint;

typedef DemoWallet = ({
  String id,
  String title,
  String description,
  int sats,
  bool liquid,
  bool watchOnly,
});

final demoWallets = <DemoWallet>[
  _wallet(
    id: 'atlas-btc',
    title: 'Secure Bitcoin',
    description: 'Bitcoin network',
  ),
  _wallet(
    id: 'atlas-lbtc',
    title: 'Instant payments',
    description: 'Liquid and Lightning',
    liquid: true,
  ),
  _wallet(
    id: 'atlas-cold',
    title: 'Cold storage',
    description: 'Watch-Only',
    watchOnly: true,
  ),
];

DemoWallet _wallet({
  required String id,
  required String title,
  required String description,
  bool liquid = false,
  bool watchOnly = false,
}) => (
  id: id,
  title: title,
  description: description,
  sats: (demoCoins[id] ?? const <DemoCoin>[]).fold(
    0,
    (sum, coin) => sum + coin.sats,
  ),
  liquid: liquid,
  watchOnly: watchOnly,
);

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

const demoCoins = <String, List<DemoCoin>>{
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
      label: 'Savings',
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
      label: 'Change',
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
      label: 'Reserve',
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
      label: 'Cold storage',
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
      label: 'Instant payments',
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
      label: 'Savings',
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
      label: 'Change',
      depth: 3,
      isReceive: false,
    ),
  ],
};

typedef DemoAddress = ({String value, int sats, bool used});

List<DemoAddress> demoAddresses(String? walletId, {required bool receive}) {
  final balances = <String, int>{};
  for (final coin in demoCoins[walletId] ?? const <DemoCoin>[]) {
    if (coin.isReceive != receive) continue;
    balances.update(
      coin.address,
      (sats) => sats + coin.sats,
      ifAbsent: () => coin.sats,
    );
  }
  return [
    for (final entry in balances.entries)
      (value: entry.key, sats: entry.value, used: true),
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

const demoWalletUnavailable =
    'Your wallets could not be loaded. Check your connection and try again.';

const demoWalletCurrencies = <WalletFiatCurrency>[
  (code: 'USD', label: '🇺🇸 USD'),
  (code: 'CAD', label: '🇨🇦 CAD'),
  (code: 'MXN', label: '🇲🇽 MXN'),
  (code: 'CRC', label: '🇨🇷 CRC'),
  (code: 'EUR', label: '🇪🇺 EUR'),
  (code: 'ARS', label: '🇦🇷 ARS'),
  (code: 'COP', label: '🇨🇴 COP'),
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
    sats * rate / 100000000,
    currency,
  ).replaceFirst(RegExp(r'\.00 (?=[A-Z]{3}$)'), ' ');
}

String demoWalletQuoteAmount(int sats, String currency) =>
    FormatAmount.fiat(sats * demoWalletPrice(currency) / 100000000, '').trim();
