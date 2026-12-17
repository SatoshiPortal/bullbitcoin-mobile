import 'package:preferences/preferences.dart';
import 'package:bull_ui/bull_ui.dart' show BullListRowDensity;
import 'package:bull_ui/pages.dart';
import 'package:settings/src/widgets/amount_input_mode_setting.dart';
import 'package:settings/src/l10n.dart';

import '../../translation_warning_bottom_sheet.dart';

import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/settings_item.dart';
import 'package:settings/src/widgets/dark_mode_switch.dart';
import 'package:settings/src/widgets/payment_animations_switch.dart';
import 'package:settings/src/widgets/screen_capture_protection_switch.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_pricer/bull_pricer.dart' show SupportedCurrency;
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
    final bitcoinUnit = context.select(
      (SettingsCubit cubit) => cubit.state.bitcoinUnit,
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
      SettingsItemId.bitcoinUnit when bitcoinUnit != null =>
        SettingsPickerControl<BitcoinUnit>(
          tooltip: context.loc.settingsBitcoinUnitTitle,
          value: bitcoinUnit,
          items: [
            for (final unit in BitcoinUnit.values)
              (value: unit, label: unit.code),
          ],
          onChanged: (unit) {
            if (unit != bitcoinUnit) {
              context.read<SettingsCubit>().toggleSatsUnit(
                unit == BitcoinUnit.sats,
              );
            }
          },
        ),
      SettingsItemId.screenPrivacy => const ScreenCaptureProtectionSwitch(),
      SettingsItemId.paymentAnimations => const PaymentAnimationsSwitch(),
      _ => null,
    };

    // A switch has no text of its own, so it borrows its row's title; a
    // picker already reads its value and keeps the tile's single title.
    Widget? namedTrailingFor(SettingsItem item) {
      final trailing = trailingFor(item.id);
      return switch (item.id) {
        SettingsItemId.theme ||
        SettingsItemId.screenPrivacy ||
        SettingsItemId.paymentAnimations when trailing != null =>
          SettingsNamedControl(label: item.title, child: trailing),
        _ => trailing,
      };
    }

    final loc = context.loc;
    return SettingsListPage(
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      title: loc.settingsAppTitle,
      rows: [
        for (final (section, title, order) in [
          (
            SettingsItemSection.general,
            loc.settingsGeneralSection,
            const [
              SettingsItemId.language,
              SettingsItemId.currency,
              SettingsItemId.bitcoinUnit,
              SettingsItemId.amountInput,
              SettingsItemId.shortcuts,
            ],
          ),
          (
            SettingsItemSection.security,
            loc.settingsSecuritySection,
            const [
              SettingsItemId.securityPin,
              SettingsItemId.screenPrivacy,
              SettingsItemId.tor,
              SettingsItemId.permissions,
            ],
          ),
          (
            SettingsItemSection.appearance,
            loc.settingsAppearanceSection,
            const [SettingsItemId.theme, SettingsItemId.paymentAnimations],
          ),
        ])
          SettingsListSection(
            title: title,
            rows: [
              for (final item in items.inOrder(section, order))
                if (item.id == SettingsItemId.amountInput)
                  const AmountInputModeSetting()
                else
                  item.buildTile(
                    context,
                    trailing: namedTrailingFor(item),
                    density: section == SettingsItemSection.general
                        ? BullListRowDensity.compact
                        : null,
                  ),
            ],
          ),
      ],
    );
  }
}
