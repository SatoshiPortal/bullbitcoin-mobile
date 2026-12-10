import 'package:bull_ui/pages.dart';
import 'package:exchange/exchange.dart';

import '../../../exchange_l10n.dart';
import '../../presentation/exchange_preferences_bloc.dart';
import '../../presentation/exchange_preferences_machine.dart';
import '../../presentation/exchange_settings_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class ExchangePreferencesScreen extends StatefulWidget {
  final Future<void> Function(BuildContext) refreshSession;

  const ExchangePreferencesScreen({required this.refreshSession, super.key});

  @override
  State<ExchangePreferencesScreen> createState() =>
      _ExchangePreferencesScreenState();
}

class _ExchangePreferencesScreenState extends State<ExchangePreferencesScreen> {
  @override
  Widget build(BuildContext context) {
    final state = context.watch<ExchangePreferencesBloc>().state;

    final preferences = shownPreferences(state);
    final bloc = context.read<ExchangePreferencesBloc>();
    return BlocListener<ExchangePreferencesBloc, PreferencesState>(
      // Only a write whose values are all on screen is reported as saved
      // (SET-2).
      listenWhen: (previous, current) =>
          previous is! PreferencesSaved && current is PreferencesSaved,
      listener: (context, state) {
        BullSnackBar.show(
          context,
          message: context.loc.exchangeAppSettingsSaveSuccessMessage,
        );
        widget.refreshSession(context);
      },
      child: ExchangeAppSettingsPage(
        settingsAppSettingsTitle: context.loc.settingsAppSettingsTitle,
        preferredLanguageLabel:
            context.loc.exchangeAppSettingsPreferredLanguageLabel,
        defaultCurrencyLabel:
            context.loc.exchangeAppSettingsDefaultCurrencyLabel,
        validationWarning: context.loc.exchangeAppSettingsValidationWarning,
        saveButton: context.loc.exchangeAppSettingsSaveButton,
        emailNotificationsLabel:
            context.loc.exchangeAppSettingsEmailNotificationsLabel,
        emailNotificationsDescription:
            context.loc.exchangeAppSettingsEmailNotificationsDescription,
        onBack: () => context.pop(),
        loading: state is PreferencesLoading,
        saving: state is PreferencesSaving,
        showEditor: preferences != null,
        hasUnsetValues: preferences?.isComplete == false,
        emailEnabled: preferences?.emailNotificationsEnabled ?? false,
        language: preferences?.language,
        currency: preferences?.currency,
        saveError: switch (state) {
          PreferencesSaveFailed(:final failure) => failure.toTranslated(
            context,
          ),
          _ => null,
        },
        loadError: switch (state) {
          PreferencesLoadFailed(:final failure) => failure.toTranslated(
            context,
          ),
          PreferencesSignedOut() => context.loc.exchangeSettingsSignedOut,
          _ => null,
        },
        retryLabel: context.loc.retry,
        onRetry: state is PreferencesLoadFailed
            ? () => bloc.add(const PreferencesRetryPressed())
            : null,
        onLanguage: (code) => bloc.add(PreferencesLanguageChosen(code)),
        onCurrency: (code) => bloc.add(PreferencesCurrencyChosen(code)),
        onEmail: (value) => bloc.add(PreferencesEmailToggled(value)),
        onSave: () => bloc.add(const PreferencesSavePressed()),
        languages: [
          for (final lang in ExchangeLanguage.values)
            BullPickerItem(value: lang.code, label: lang.displayName),
        ],
        currencies: [
          for (final currency in FiatCurrency.values)
            BullPickerItem(value: currency.code, label: currency.code),
        ],
      ),
    );
  }
}
