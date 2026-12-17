import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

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

const demoCoins = <String, List<DemoCoin>>{
  demoBitcoinWalletId: [
    (
      id: 'sample-savings',
      sats: 1178000,
      address: 'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4f3',
      label: 'Savings',
      depth: 12,
      isReceive: true,
    ),
    (
      id: 'sample-change',
      sats: 52000,
      address: 'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswd',
      label: 'Change',
      depth: 0,
      isReceive: false,
    ),
    (
      id: 'sample-reserve',
      sats: 18000,
      address: 'bc1qqgpqyqszqgpqyqszqgpqyqszqgpqyqsz4desz8',
      label: 'Reserve',
      depth: 6,
      isReceive: true,
    ),
  ],
  demoColdWalletId: [
    (
      id: 'sample-cold',
      sats: 42000,
      address: 'bc1qqvpsxqcrqvpsxqcrqvpsxqcrqvpsxqcr5ac3gx',
      label: 'Cold storage',
      depth: 36,
      isReceive: true,
    ),
  ],
  demoLiquidWalletId: [
    (
      id: 'sample-liquid',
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
      sats: 125000,
      address: 'bc1qpqyqszqgpqyqszqgpqyqszqgpqyqszqg23t9q4',
      label: 'Savings',
      depth: 10,
      isReceive: true,
    ),
    (
      id: 'sample-imported-change',
      sats: 21000,
      address: 'bc1qpyysjzgfpyysjzgfpyysjzgfpyysjzgftp2y25',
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
          'bc1qqszqgpqyqszqgpqyqszqgpqyqszqgpqy5dl506',
          'bc1qq5zs2pg9q5zs2pg9q5zs2pg9q5zs2pg94a749m',
        ],
        demoSavingsWalletId => const [
          'bc1qpg9q5zs2pg9q5zs2pg9q5zs2pg9q5zs269vppz',
        ],
        demoColdWalletId => const [
          'bc1qqurswpc8qurswpc8qurswpc8qurswpc89fe3yv',
          'bc1qpv9skzctpv9skzctpv9skzctpv9skzctm4dqtr',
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
String demoWalletQuote(int sats, String currency) {
  final rate = switch (currency) {
    'CAD' => 125000,
    'MXN' => 1650000,
    'CRC' => 47000000,
    'EUR' => 85000,
    'ARS' => 128000000,
    'COP' => 365000000,
    _ => 92000,
  };
  return FormatAmount.fiat(
    sats * rate / 100000000,
    currency,
  ).replaceFirst(RegExp(r'\.00 (?=[A-Z]{3}$)'), ' ');
}
