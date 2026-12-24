import 'package:preferences/preferences.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullListRowDensity,
        SettingsListPage,
        SettingsListRow,
        SettingsListSection,
        SettingsNamedControl,
        SettingsSegmentedRow,
        showSettingsPickerSheet;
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

  String _currencyLabel(String code) {
    final flag = SupportedCurrency.tryFromCode(code)?.flag;
    return flag == null || flag.isEmpty ? code : '$flag $code';
  }

  Future<void> _pickLanguage(
    BuildContext context,
    Language currentLanguage,
  ) async {
    final picked = await showSettingsPickerSheet<Language>(
      context: context,
      title: context.loc.settingsLanguageTitle,
      selected: currentLanguage,
      options: [
        for (final language in Language.values)
          (value: language, label: language.label),
      ],
    );
    if (picked == null || !context.mounted) return;
    context.read<SettingsCubit>().changeLanguage(picked);
    if (picked.isMachineTranslated) {
      await TranslationWarningBottomSheet.show(context);
    }
  }

  Future<void> _pickCurrency(
    BuildContext context,
    String currency,
    List<String> availableCurrencies,
  ) async {
    final picked = await showSettingsPickerSheet<String>(
      context: context,
      title: context.loc.currencySettingsDefaultFiatCurrencyLabel,
      selected: currency,
      options: [
        for (final code in availableCurrencies)
          (value: code, label: _currencyLabel(code)),
      ],
    );
    if (picked == null || picked == currency || !context.mounted) return;
    context.read<SettingsCubit>().changeCurrency(picked);
  }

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
      SettingsItemId.theme => const DarkModeSwitch(),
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
                switch (item.id) {
                  SettingsItemId.language => SettingsListRow(
                    icon: item.icon,
                    title: item.title,
                    status: currentLanguage.label,
                    density: BullListRowDensity.compact,
                    onTap: () => _pickLanguage(context, currentLanguage),
                  ),
                  SettingsItemId.currency => SettingsListRow(
                    icon: item.icon,
                    title: item.title,
                    status: currency != null ? _currencyLabel(currency) : null,
                    density: BullListRowDensity.compact,
                    onTap:
                        currency != null &&
                            availableCurrencies != null &&
                            availableCurrencies.isNotEmpty
                        ? () => _pickCurrency(
                            context,
                            currency,
                            availableCurrencies,
                          )
                        : null,
                  ),
                  SettingsItemId.bitcoinUnit when bitcoinUnit != null =>
                    _BitcoinUnitSetting(
                      icon: item.icon,
                      title: item.title,
                      bitcoinUnit: bitcoinUnit,
                    ),
                  SettingsItemId.amountInput => const AmountInputModeSetting(),
                  _ => item.buildTile(
                    context,
                    trailing: namedTrailingFor(item),
                    density: section == SettingsItemSection.general
                        ? BullListRowDensity.compact
                        : null,
                  ),
                },
            ],
          ),
      ],
    );
  }
}

class _BitcoinUnitSetting extends StatefulWidget {
  final IconData icon;
  final String title;
  final BitcoinUnit bitcoinUnit;

  const _BitcoinUnitSetting({
    required this.icon,
    required this.title,
    required this.bitcoinUnit,
  });

  @override
  State<_BitcoinUnitSetting> createState() => _BitcoinUnitSettingState();
}

class _BitcoinUnitSettingState extends State<_BitcoinUnitSetting> {
  bool _writing = false;

  Future<void> _select(BitcoinUnit unit) async {
    if (_writing || unit == widget.bitcoinUnit) return;
    setState(() => _writing = true);
    try {
      await context.read<SettingsCubit>().toggleSatsUnit(
        unit == BitcoinUnit.sats,
      );
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsSegmentedRow<BitcoinUnit>(
    icon: widget.icon,
    title: widget.title,
    value: widget.bitcoinUnit,
    enabled: !_writing,
    options: [
      for (final unit in BitcoinUnit.values) (value: unit, label: unit.code),
    ],
    onChanged: _select,
  );
}
