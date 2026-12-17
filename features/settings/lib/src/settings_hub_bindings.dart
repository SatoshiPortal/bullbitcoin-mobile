import 'package:bull_exchange/bull_exchange.dart';
import 'package:exchange/exchange.dart';
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:settings/generated/l10n/settings_localizations.dart';

import 'settings_menu.dart';

import 'settings_item.dart';

/// Projects the catalogue shared by the Settings screens and search.
abstract final class SettingsHubBindings {
  static SettingsMenu menuOf(BuildContext context) {
    final access = context.watch<ExchangeAccess?>();
    final items = settingsItemsOf(context);
    final loc = context.loc;
    final isSuperuser = context.select(
      (SettingsCubit cubit) => cubit.state.isSuperuser ?? false,
    );
    return (
      entries: [
        for (final item in items)
          item.hubEntry(
            homeSubtitle: switch (item.id) {
              SettingsItemId.appSettings => loc.settingsHubAppSubtitle,
              SettingsItemId.walletSettings => loc.settingsHubWalletSubtitle,
              SettingsItemId.about => loc.settingsHubAboutSubtitle,
              SettingsItemId.dangerZone => loc.settingsHubDangerSubtitle,
              _ => null,
            },
            homeStatus: item.id == SettingsItemId.exchange
                ? exchangeStatus(loc, access)
                : null,
          ),
        ...exchangeSectionEntries(
          context.loc,
          access: access,
          exchangeVisible: items.any(
            (item) => item.id == SettingsItemId.exchange,
          ),
          websiteOnly: ExchangePlatform.current.websiteOnly(
            isSuperuser: isSuperuser,
          ),
        ),
      ],
      appVersion: context.select(
        (SettingsCubit cubit) => cubit.state.appVersion,
      ),
    );
  }

  static String? exchangeStatus(
    SettingsLocalizations loc,
    ExchangeAccess? access,
  ) => switch (access) {
    ExchangeAccessSignedIn() ||
    ExchangeAccessExpiring() => loc.settingsHubExchangeIn,
    ExchangeAccessSignedOut() => loc.settingsHubExchangeOut,
    ExchangeAccessDisabled() => loc.settingsHubExchangeOff,
    _ => null,
  };

  static Iterable<SettingsEntry> exchangeSectionEntries(
    SettingsLocalizations loc, {
    required ExchangeAccess? access,
    required bool exchangeVisible,
    required bool websiteOnly,
  }) sync* {
    if (!exchangeVisible || websiteOnly || access is! ExchangeAccessSignedIn) {
      return;
    }
    for (final entry in exchangeSettingsSearchEntries(loc.localeName)) {
      yield SettingsEntry(
        id: 'exchange-${entry.id}',
        title: entry.title,
        breadcrumbs: [
          loc.settingsScreenTitle,
          loc.settingsExchangeTitle,
          entry.groupTitle,
          if (entry.title != entry.groupTitle) entry.title,
        ],
        icon: Icons.currency_exchange,
        open: (context) =>
            ExchangeAccessSettingsNavigation.open(context, group: entry.group),
        keywords: entry.keywords,
      );
    }
  }

  static SettingsLabels labelsOf(BuildContext context) => (
    title: context.loc.settingsScreenTitle,
    searchHint: context.loc.settingsSearchHint,
    searchStartTyping: context.loc.settingsSearchStartTyping,
    searchNoResults: context.loc.settingsSearchNoResults,
    appVersionLabel: context.loc.settingsAppVersionLabel,
    copyVersionLabel: context.loc.settingsHubCopyVersion,
    healthChecking: context.loc.settingsHubChecking,
    healthOperational: context.loc.settingsHubOperational,
    healthDegraded: context.loc.settingsHubDegraded,
  );
}
