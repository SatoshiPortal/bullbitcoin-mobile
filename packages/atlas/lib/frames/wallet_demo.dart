import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

const demoWallets = [
  (
    id: 'atlas-btc',
    title: 'Secure Bitcoin',
    description: 'Bitcoin network',
    sats: 1248000,
    liquid: false,
    watchOnly: false,
  ),
  (
    id: 'atlas-lbtc',
    title: 'Instant payments',
    description: 'Liquid and Lightning',
    sats: 375000,
    liquid: true,
    watchOnly: false,
  ),
  (
    id: 'atlas-cold',
    title: 'Cold storage',
    description: 'Watch-Only',
    sats: 42000,
    liquid: false,
    watchOnly: true,
  ),
];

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
