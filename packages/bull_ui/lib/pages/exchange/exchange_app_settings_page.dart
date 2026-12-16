import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: settingsAppSettingsTitle,
          onBack: onBack,
        ),
      ),
      body: Column(
        children: [
          BullFadingLinearProgress(
            trigger: loading,
            backgroundColor: context.bull.surface,
            foregroundColor: context.bull.primary,
          ),
          Expanded(child: _buildContent(context)),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    if (!showEditor) {
      if (loadError case final message?) {
        final error = BullText(
          message,
          style: context.bullType.body.copyWith(color: context.bull.error),
        );
        return Center(
          child: onRetry == null
              ? Padding(
                  padding: const EdgeInsets.all(BullSpacing.md),
                  child: error,
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    error,
                    const Gap(BullSpacing.md),
                    BullButton.secondary(label: retryLabel, onPressed: onRetry),
                  ],
                ),
        );
      }
      return const SizedBox.shrink();
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(BullSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildDropdownField(
              context,
              preferredLanguageLabel,
              language,
              languages,
              onLanguage,
            ),
            const Gap(BullSpacing.lg),
            _buildDropdownField(
              context,
              defaultCurrencyLabel,
              currency,
              currencies,
              onCurrency,
            ),
            const Gap(BullSpacing.xl),
            _EmailNotificationsToggle(
              enabled: emailEnabled,
              label: emailNotificationsLabel,
              description: emailNotificationsDescription,
              onChanged: onEmail,
            ),
            const Spacer(),
            if (hasUnsetValues) ...[
              BullText(
                validationWarning,
                style: context.bullType.label
                    .copyWith(fontWeight: FontWeight.w400)
                    .copyWith(color: context.bull.error),
              ),
              const Gap(BullSpacing.md),
            ],
            if (saveError case final error?) ...[
              BullInfoCard(
                description: error,
                tagColor: context.bull.error,
                bgColor: context.bull.errorContainer,
                onTap: onSave,
              ),
              const Gap(BullSpacing.md),
            ],
            SizedBox(
              width: double.infinity,
              child: BullButton.primary(
                label: saveButton,
                onPressed: (saving || hasUnsetValues) ? null : onSave,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDropdownField(
    BuildContext context,
    String label,
    String? selectedValue,
    List<ExchangePreferenceOption> items,
    ValueChanged<String> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BullText(
          label,
          style: context.bullType.caption.copyWith(
            color: context.bull.onSurface,
            fontWeight: FontWeight.w500,
          ),
        ),
        const Gap(BullSpacing.xs),
        MergeSemantics(
          child: Semantics(
            label: label,
            child: BullDropdown<String>(
              value: selectedValue,
              items: [
                for (final item in items)
                  BullPickerItem(value: item.value, label: item.label),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmailNotificationsToggle extends StatelessWidget {
  const _EmailNotificationsToggle({
    required this.enabled,
    required this.label,
    required this.description,
    required this.onChanged,
  });

  final bool enabled;
  final String label;
  final String description;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(BullSpacing.md),
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        boxShadow: [
          BoxShadow(
            color: context.bull.overlay.withValues(alpha: 0.05),
            spreadRadius: 1,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: BullText(
                    label,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Gap(BullSpacing.xxs),
                BullText(
                  description,
                  style: context.bullType.label
                      .copyWith(fontWeight: FontWeight.w400)
                      .copyWith(color: context.bull.textMuted),
                ),
              ],
            ),
          ),
          MergeSemantics(
            child: Semantics(
              label: label,
              child: BullSwitch(value: enabled, onChanged: onChanged),
            ),
          ),
        ],
      ),
    );
  }
}
