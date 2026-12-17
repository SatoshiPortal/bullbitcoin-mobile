import 'package:preferences/preferences.dart';
import 'package:bull_ui/pages.dart';
import 'package:settings/src/widgets/amount_input_mode_setting.dart';
import 'package:settings/src/developer_switches.dart';
import 'package:settings/src/l10n.dart';

import '../../translation_warning_bottom_sheet.dart';

import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/settings_item.dart';
import 'package:settings/src/widgets/dark_mode_switch.dart';
import 'package:settings/src/widgets/dev_mode_switch.dart';
import 'package:settings/src/widgets/payment_animations_switch.dart';
import 'package:settings/src/widgets/screen_capture_protection_switch.dart';
import 'package:settings/src/widgets/testnet_mode_switch.dart';
import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_pricer/bull_pricer.dart' show SupportedCurrency;
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class AppSettingsView extends StatelessWidget {
  const AppSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final currentLanguage = context.select(
      (SettingsCubit cubit) =>
          cubit.state.language ?? Language.unitedStatesEnglish,
    );
    final currency = context.select(
      (SettingsCubit cubit) => cubit.state.currencyCode,
    );
    final availableCurrencies = BitcoinPriceFeature.watchCurrencies(context);
    final items = settingsItemsOf(context);
    final developerOptions = context.select(
      (SettingsCubit cubit) =>
          cubit.state.isSuperuser == true &&
          cubit.state.isDevModeEnabled == true,
    );

    Widget? trailingFor(SettingsItemId id) => switch (id) {
      SettingsItemId.language => SettingsLanguageControl<Language>(
        value: currentLanguage,
        languages: [
          for (final language in Language.values)
            (value: language, label: language.label),
        ],
        onChanged: (lang) {
          context.read<SettingsCubit>().changeLanguage(lang);
          if (lang.isMachineTranslated) {
            TranslationWarningBottomSheet.show(context);
          }
        },
      ),
      SettingsItemId.currency =>
        currency == null ||
                availableCurrencies == null ||
                availableCurrencies.isEmpty
            ? null
            : SettingsPickerControl<String>(
                tooltip: context.loc.currencySettingsDefaultFiatCurrencyLabel,
                value: currency,
                items: [
                  for (final code in availableCurrencies)
                    (
                      value: code,
                      label:
                          '${SupportedCurrency.tryFromCode(code)?.flag ?? ''} $code',
                    ),
                ],
                onChanged: (picked) {
                  if (picked == currency) return;
                  context.read<SettingsCubit>().changeCurrency(picked);
                },
              ),
      SettingsItemId.theme => const DarkModeSwitch(),
      SettingsItemId.screenPrivacy => const ScreenCaptureProtectionSwitch(),
      SettingsItemId.paymentAnimations => const PaymentAnimationsSwitch(),
      SettingsItemId.devMode => const DevModeSwitch(),
      SettingsItemId.testnetMode => const TestnetModeSwitch(),
      _ => null,
    };

    // A switch has no text of its own, so it borrows its row's title; a
    // picker already reads its value and keeps the tile's single title.
    Widget? namedTrailingFor(SettingsItem item) {
      final trailing = trailingFor(item.id);
      return switch (item.id) {
        SettingsItemId.theme ||
        SettingsItemId.screenPrivacy ||
        SettingsItemId.paymentAnimations ||
        SettingsItemId.devMode when trailing != null => SettingsNamedControl(
          label: item.title,
          child: trailing,
        ),
        _ => trailing,
      };
    }

    return BlocListener<SettingsCubit, SettingsState>(
      // Turning dev mode off revokes the SP wallet. The revoke leaves a
      // `.revoked` sentinel even when the on-disk delete fails, so the wallet
      // is unloadable but still there; the user is the only one who can retry.
      listenWhen: (previous, current) =>
          !previous.revokeSpFailed && current.revokeSpFailed,
      listener: (context, state) => BullSnackBar.show(
        context,
        message: context.loc.settingsDevModeSpRevokeFailed,
      ),
      child: SettingsListPage(
        onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
            ? () => Navigator.maybePop(context)
            : null,
        title: context.loc.settingsAppSettingsTitle,
        rows: [
          for (final item in items.inSection(SettingsItemSection.app)) ...[
            item.buildTile(context, trailing: namedTrailingFor(item)),
            if (item.id == SettingsItemId.currency)
              const AmountInputModeSetting(),
          ],
          if (developerOptions)
            for (final build in DeveloperSwitchesScope.of(context))
              build(context),
        ],
      ),
    );
  }
}
