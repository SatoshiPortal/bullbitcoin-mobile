import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../settings/settings_list_page.dart';

typedef ExchangePreferenceOption = ({String value, String label});

class ExchangeAppSettingsPage extends StatelessWidget {
  final String settingsAppSettingsTitle;
  final String preferredLanguageLabel;
  final String defaultCurrencyLabel;
  final String validationWarning;
  final String saveButton;
  final String emailNotificationsLabel;
  final String emailNotificationsDescription;
  final bool loading;
  final bool saving;
  final bool hasUnsetValues;
  final bool emailEnabled;
  final String? language;
  final String? currency;
  final String? saveError;
  final String? loadError;
  final bool showEditor;
  final String retryLabel;
  final VoidCallback? onRetry;
  final VoidCallback onBack;
  final ValueChanged<String> onLanguage;
  final ValueChanged<String> onCurrency;
  final ValueChanged<bool> onEmail;
  final VoidCallback onSave;
  final List<ExchangePreferenceOption> languages;
  final List<ExchangePreferenceOption> currencies;

  const ExchangeAppSettingsPage({
    required this.settingsAppSettingsTitle,
    required this.preferredLanguageLabel,
    required this.defaultCurrencyLabel,
    required this.validationWarning,
    required this.saveButton,
    required this.emailNotificationsLabel,
    required this.emailNotificationsDescription,
    this.loading = false,
    this.saving = false,
    this.hasUnsetValues = false,
    this.emailEnabled = false,
    this.language,
    this.currency,
    this.saveError,
    this.loadError,
    this.showEditor = true,
    required this.retryLabel,
    this.onRetry,
    required this.onBack,
    required this.onLanguage,
    required this.onCurrency,
    required this.onEmail,
    required this.onSave,
    required this.languages,
    required this.currencies,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final problem = hasUnsetValues ? validationWarning : saveError;
    return BullPageShell(
      title: settingsAppSettingsTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(
        trigger: loading,
        backgroundColor: colors.surface,
        foregroundColor: colors.primary,
      ),
      body: showEditor ? _editor(context) : _loadProblem(context),
      footer: showEditor
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (problem case final message?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: context.bullType.body.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                  const Gap(BullSpacing.sm),
                ],
                BullButton.primary(
                  label: saveButton,
                  uppercase: true,
                  onPressed: (saving || hasUnsetValues) ? null : onSave,
                ),
              ],
            )
          : null,
    );
  }

  Widget _loadProblem(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Gap(BullSpacing.lg),
      if (loadError case final message?) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(color: context.bull.error),
          ),
        ),
        if (onRetry case final retry?) ...[
          const Gap(BullSpacing.md),
          BullButton.secondary(label: retryLabel, onPressed: retry),
        ],
      ],
    ],
  );

  /// The app settings' rows: the value on the right, picked in the same
  /// sheet ([showSettingsPickerSheet]).
  Widget _editor(BuildContext context) => BullListGroup(
    children: [
      _picker(
        context,
        Icons.payments_outlined,
        defaultCurrencyLabel,
        currency,
        currencies,
        onCurrency,
      ),
      _picker(
        context,
        Icons.language,
        preferredLanguageLabel,
        language,
        languages,
        onLanguage,
      ),
      MergeSemantics(
        child: BullListRow(
          icon: Icons.mail_outline,
          title: emailNotificationsLabel,
          subtitle: emailNotificationsDescription,
          density: BullListRowDensity.tall,
          trailing: BullSwitch(value: emailEnabled, onChanged: onEmail),
        ),
      ),
    ],
  );

  Widget _picker(
    BuildContext context,
    IconData icon,
    String title,
    String? selected,
    List<ExchangePreferenceOption> items,
    ValueChanged<String> onChanged,
  ) => SettingsListRow(
    icon: icon,
    title: title,
    status: items.where((item) => item.value == selected).firstOrNull?.label,
    // The settings hub's row height.
    density: BullListRowDensity.standard,
    onTap: () async {
      final picked = await showSettingsPickerSheet<String>(
        context: context,
        title: title,
        options: items,
        selected: selected,
      );
      if (picked != null) onChanged(picked);
    },
  );
}
