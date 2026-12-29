import 'package:bull_ui/bull_ui.dart';

import 'package:shortcuts_pages/shortcuts_pages.dart';

import 'domain/shortcut.dart';

extension ShortcutPresentation on Shortcut {
  String label(ShortcutsLocalizations l10n, {bool amountsHidden = false}) =>
      switch (this) {
        Shortcut.toggleAmounts => amountsHidden ? l10n.show : l10n.hide,
        Shortcut.pay => l10n.pay,
        Shortcut.transfer => l10n.transfer,
        Shortcut.map => l10n.map,
        Shortcut.history => l10n.history,
        Shortcut.exchange => l10n.quickActionTrade,
      };

  String fullLabel(ShortcutsLocalizations l10n, {bool amountsHidden = false}) =>
      switch (this) {
        Shortcut.toggleAmounts =>
          amountsHidden ? l10n.showAmounts : l10n.hideAmounts,
        Shortcut.transfer => l10n.transfer,
        _ => label(l10n, amountsHidden: amountsHidden),
      };

  /// What the action does, under its name in the More sheet.
  String? caption(ShortcutsLocalizations l10n) => switch (this) {
    Shortcut.pay => l10n.payCaption,
    Shortcut.transfer => l10n.transferCaption,
    Shortcut.exchange => l10n.exchangeCaption,
    Shortcut.map || Shortcut.history || Shortcut.toggleAmounts => null,
  };

  IconData get icon => switch (this) {
    Shortcut.toggleAmounts => BullIcons.currencyBitcoin,
    Shortcut.pay => BullIcons.receiptLong,
    Shortcut.transfer => BullIcons.swapHoriz,
    Shortcut.map => BullIcons.map,
    Shortcut.history => BullIcons.history,
    Shortcut.exchange => BullIcons.candlestickChart,
  };
}
