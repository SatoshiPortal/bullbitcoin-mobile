import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/shortcuts_localizations.dart';
import 'domain/shortcut.dart';

extension ShortcutPresentation on Shortcut {
  String label(ShortcutsLocalizations l10n, {bool amountsHidden = false}) =>
      switch (this) {
        Shortcut.toggleAmounts => amountsHidden ? l10n.show : l10n.hide,
        Shortcut.pay => l10n.pay,
        Shortcut.transfer => l10n.transfer,
        Shortcut.map => l10n.map,
        Shortcut.history => l10n.history,
        Shortcut.support => l10n.support,
        Shortcut.priceHistory => l10n.priceHistory,
        Shortcut.exchange => l10n.quickActionTrade,
        Shortcut.buy => l10n.buy,
        Shortcut.sell => l10n.sell,
      };

  String fullLabel(ShortcutsLocalizations l10n, {bool amountsHidden = false}) =>
      switch (this) {
        Shortcut.toggleAmounts =>
          amountsHidden ? l10n.showAmounts : l10n.hideAmounts,
        Shortcut.priceHistory => l10n.priceHistoryFull,
        Shortcut.transfer => l10n.transfer,
        Shortcut.support => l10n.supportFull,
        _ => label(l10n, amountsHidden: amountsHidden),
      };

  /// What the action does, under its name in the More sheet.
  String? caption(ShortcutsLocalizations l10n) => switch (this) {
    Shortcut.pay => l10n.payCaption,
    Shortcut.sell => l10n.sellCaption,
    Shortcut.transfer => l10n.transferCaption,
    Shortcut.exchange => l10n.exchangeCaption,
    Shortcut.map ||
    Shortcut.history ||
    Shortcut.support ||
    Shortcut.priceHistory ||
    Shortcut.toggleAmounts ||
    Shortcut.buy => null,
  };

  IconData get icon => switch (this) {
    Shortcut.toggleAmounts => BullIcons.currencyBitcoin,
    Shortcut.pay => BullIcons.receiptLong,
    Shortcut.transfer => BullIcons.swapHoriz,
    Shortcut.map => BullIcons.map,
    Shortcut.history => BullIcons.history,
    Shortcut.support => BullIcons.supportAgent,
    Shortcut.priceHistory => BullIcons.showChart,
    Shortcut.exchange => BullIcons.candlestickChart,
    Shortcut.buy => BullIcons.currencyBitcoin,
    Shortcut.sell => BullIcons.paymentsOutlined,
  };
}
