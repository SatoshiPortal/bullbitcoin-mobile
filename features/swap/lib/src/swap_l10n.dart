import 'domain/entities/swap_wallet.dart';

import 'package:flutter/widgets.dart';

import '../generated/l10n/swap_localizations.dart';

SwapLocalizations swapCopy(String localeName) {
  final tag = localeName.replaceAll('_', '-').toLowerCase();
  final supported = SwapLocalizations.supportedLocales;
  for (final locale in supported) {
    if (locale.toLanguageTag().toLowerCase() == tag) {
      return lookupSwapLocalizations(locale);
    }
  }
  final language = Locale(tag.split('-').first);
  return lookupSwapLocalizations(
    supported.contains(language) ? language : const Locale('en'),
  );
}

extension SwapCopyContext on BuildContext {
  SwapLocalizations get loc =>
      Localizations.of<SwapLocalizations>(this, SwapLocalizations) ??
      swapCopy(Localizations.localeOf(this).toLanguageTag());

  SwapLocalizations get swapCopyForLocale =>
      swapCopy(Localizations.localeOf(this).toLanguageTag());
}

extension SwapWalletLabel on SwapWallet {
  String swapWalletLabel(BuildContext context) {
    if (!isDefault) {
      return label ??
          (id.endsWith(':regtest')
              ? id.substring(0, id.length - ':regtest'.length)
              : id);
    }
    final copy = context.swapCopyForLocale;
    return isLiquid
        ? copy.globalDefaultLiquidWalletLabel
        : copy.globalDefaultBitcoinWalletLabel;
  }
}
