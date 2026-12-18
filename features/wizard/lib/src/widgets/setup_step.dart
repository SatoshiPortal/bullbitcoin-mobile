import 'package:bull_pricer/bull_pricer.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:settings/settings.dart'
    show ErrorReportingConsentTile, TranslationWarningBottomSheet;
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';
import 'package:wizard/src/domain/usecase/probe_wizard_server_usecase.dart';
import 'package:wizard/src/widgets/wizard_server_sheet.dart';
import 'package:wizard/src/wizard_localizations_context.dart';

/// `w-setup` / `w-privacy-net`: the single settings page of the wizard.
///
/// The usage statistics and crash report consents with their "Why we ask"
/// sheet, the network privacy switch revealing the custom server
/// rows, the superuser rows once unlocked, then Continue with the language
/// and currency links under it. Background tasks stay on by default and the
/// notification permission is asked when the user continues.
class SetupStep extends StatefulWidget {
  const SetupStep({
    super.key,
    required this.language,
    required this.defaultCurrency,
    required this.onLanguagePicked,
    required this.onCurrencyPicked,
    required this.reporting,
    required this.onReportingChanged,
    required this.statistics,
    required this.onStatisticsChanged,
    required this.onBack,
    required this.onSkip,
    required this.onContinue,
    required this.electrumServer,
    required this.mempoolServer,
    required this.network,
    required this.electrumProbe,
    required this.mempoolProbe,
    required this.onElectrumServerPicked,
    required this.onMempoolServerPicked,
    this.superuserOptions,
  });

  final Language language;
  final String defaultCurrency;
  final ValueChanged<Language> onLanguagePicked;
  final ValueChanged<String> onCurrencyPicked;
  final bool reporting;
  final ValueChanged<bool> onReportingChanged;
  final bool statistics;
  final ValueChanged<bool> onStatisticsChanged;
  final VoidCallback onBack;
  final VoidCallback onSkip;
  final VoidCallback onContinue;

  /// Network privacy selections made on this page, staged until the app is
  /// initialised and then applied by the network feature.
  final WizardServerChoice? electrumServer;
  final WizardServerChoice? mempoolServer;
  final BitcoinNetwork network;
  final WizardServerProbe electrumProbe;
  final WizardServerProbe mempoolProbe;
  final ValueChanged<({String url, bool enableSsl})> onElectrumServerPicked;
  final ValueChanged<({String url, bool enableSsl})> onMempoolServerPicked;

  /// Extra section appended once the superuser mode is unlocked.
  final Widget? superuserOptions;

  @override
  State<SetupStep> createState() => _SetupStepState();
}

class _SetupStepState extends State<SetupStep> {
  /// Reveals the custom server rows (prototype `w-privacy-net`).
  bool _networkPrivacy = false;

  Future<void> _pickLanguage() async {
    final picked = await BullBottomSheet.show<Language>(
      context: context,
      child: BullPickerSheet<Language>(
        title: context.loc.settingsLanguageTitle,
        options: Language.values,
        isSelected: (option) => option == widget.language,
        label: (option) => option.label,
      ),
    );
    if (picked == null || !mounted) return;
    widget.onLanguagePicked(picked);
    if (picked.isMachineTranslated) {
      await TranslationWarningBottomSheet.show(context);
    }
  }

  Future<void> _pickServer({required bool electrum}) async {
    final network = widget.network;
    final picked = await BullBottomSheet.show<({String url, bool enableSsl})>(
      context: context,
      child: WizardServerSheet(
        title: electrum
            ? context.loc.wizardElectrumTitle
            : context.loc.wizardMempoolTitle,
        hint: electrum
            ? context.loc.wizardElectrumHint
            : context.loc.wizardMempoolHint,
        electrum: electrum,
        network: network,
        probe: electrum ? widget.electrumProbe : widget.mempoolProbe,
        initial: (electrum ? widget.electrumServer : widget.mempoolServer)?.url,
        initialEnableSsl:
            (electrum ? widget.electrumServer : widget.mempoolServer)
                ?.enableSsl,
      ),
    );
    if (picked == null || !mounted || widget.network != network) return;
    if (electrum) {
      widget.onElectrumServerPicked(picked);
    } else {
      widget.onMempoolServerPicked(picked);
    }
  }

  Future<void> _pickCurrency() async {
    final picked = await BullBottomSheet.show<SupportedCurrency>(
      context: context,
      child: BullPickerSheet<SupportedCurrency>(
        title: context.loc.wizardCustomizeDefaultCurrency,
        options: SupportedCurrency.values,
        isSelected: (option) => option.code == widget.defaultCurrency,
        label: (option) => '${option.flag} ${option.code}',
      ),
    );
    if (picked == null) return;
    widget.onCurrencyPicked(picked.code);
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final colors = context.bull;
    return BullPageShell(
      collapsingTitle: loc.wizardSetupTitle,
      onBack: widget.onBack,
      resizeToAvoidBottomInset: false,
      trailing: BullButton.ghost(
        label: loc.wizardSkipButton,
        uppercase: true,
        compact: true,
        onPressed: widget.onSkip,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullText(
            loc.wizardSetupBody,
            role: BullTextRole.body,
            color: colors.textMuted,
          ),
          BullSectionHeader(
            title: loc.wizardHelpImproveSection,
            actionLabel: loc.wizardWhyWeAsk,
            showDivider: true,
            onAction: () => BullBottomSheet.show<void>(
              context: context,
              child: const _MissionSheet(),
            ),
          ),
          BullListGroup(
            children: [
              MergeSemantics(
                child: BullListRow(
                  icon: Icons.bar_chart,
                  title: loc.wizardUsageStatisticsTitle,
                  subtitle: loc.wizardUsageStatisticsSubtitle,
                  density: BullListRowDensity.tall,
                  padding: EdgeInsets.zero,
                  trailing: BullSwitch(
                    value: widget.statistics,
                    onChanged: widget.onStatisticsChanged,
                  ),
                ),
              ),
              ErrorReportingConsentTile(
                value: widget.reporting,
                onChanged: widget.onReportingChanged,
                title: loc.wizardCrashReportsTitle,
                subtitle: loc.wizardCrashReportsSubtitle,
              ),
            ],
          ),
          BullSectionHeader(title: loc.wizardPrivacySection, showDivider: true),
          BullListGroup(
            children: [
              MergeSemantics(
                child: BullListRow(
                  density: BullListRowDensity.compact,
                  icon: Icons.adjust,
                  title: loc.wizardNetworkPrivacyTitle,
                  subtitle: loc.wizardNetworkPrivacySubtitle,
                  trailing: BullSwitch(
                    value: _networkPrivacy,
                    onChanged: (value) =>
                        setState(() => _networkPrivacy = value),
                  ),
                ),
              ),
              if (_networkPrivacy) ...[
                BullListRow(
                  density: BullListRowDensity.compact,
                  title: loc.wizardElectrumTitle,
                  subtitle:
                      widget.electrumServer?.url ??
                      loc.wizardDefaultServerValue,
                  showChevron: true,
                  onTap: () => _pickServer(electrum: true),
                ),
                BullListRow(
                  density: BullListRowDensity.compact,
                  title: loc.wizardMempoolTitle,
                  subtitle:
                      widget.mempoolServer?.url ?? loc.wizardDefaultServerValue,
                  showChevron: true,
                  onTap: () => _pickServer(electrum: false),
                ),
              ],
            ],
          ),
          ?widget.superuserOptions,
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullButton.primary(
            label: loc.wizardContinueButton,
            uppercase: true,
            onPressed: widget.onContinue,
          ),
          _LocaleLinks(
            language: widget.language.label,
            currency: widget.defaultCurrency,
            languageTitle: loc.settingsLanguageTitle,
            currencyTitle: loc.wizardCustomizeDefaultCurrency,
            onLanguage: _pickLanguage,
            onCurrency: _pickCurrency,
          ),
        ],
      ),
    );
  }
}

/// The language and currency links under Continue (prototype `.more`).
class _LocaleLinks extends StatelessWidget {
  const _LocaleLinks({
    required this.language,
    required this.currency,
    required this.languageTitle,
    required this.currencyTitle,
    required this.onLanguage,
    required this.onCurrency,
  });

  final String language;
  final String currency;
  final String languageTitle;
  final String currencyTitle;
  final VoidCallback onLanguage;
  final VoidCallback onCurrency;

  @override
  Widget build(BuildContext context) {
    // The 44 dp visual row borrows the lower part of the gap above it to
    // keep the same 48 dp hit target on Android without moving the footer.
    const hitSlop = BullSizes.touchTarget - BullSizes.compactTouchTarget;
    final style = context.bullType.caption.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
      color: context.bull.text,
    );
    Widget link(String label, String semantics, VoidCallback onTap) =>
        Semantics(
          button: true,
          label: '$semantics: $label',
          // The label replaces the row's text; the action has to be carried
          // here too, otherwise the link is announced but cannot be activated.
          onTap: onTap,
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            excludeFromSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: BullSizes.touchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.xs,
                  hitSlop,
                  BullSpacing.xs,
                  0,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: BullSizes.compactTouchTarget,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(label.toUpperCase(), style: style),
                  ),
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: BullSpacing.xs - hitSlop),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: hitSlop),
            child: BullGlyph(
              BullGlyphShape.globe,
              size: 16,
              color: context.bull.text,
            ),
          ),
          const Gap(BullSpacing.xs),
          link(language, languageTitle, onLanguage),
          Padding(
            padding: const EdgeInsets.only(top: hitSlop),
            child: Text('·', style: style),
          ),
          link(currency, currencyTitle, onCurrency),
        ],
      ),
    );
  }
}

/// `w-mission`: why the app asks for statistics and crash reports.
class _MissionSheet extends StatelessWidget {
  const _MissionSheet();

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final colors = context.bull;
    return BullSheetContent(
      title: loc.wizardMissionTitle,
      respectBottomSafeArea: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Gap(BullSpacing.sm),
          BullText(
            loc.wizardMissionBody1,
            role: BullTextRole.body,
            color: colors.textSecondary,
          ),
          const Gap(BullSpacing.sm),
          BullText(
            loc.wizardMissionBody2,
            role: BullTextRole.body,
            color: colors.textSecondary,
          ),
        ],
      ),
      footer: Padding(
        padding: const EdgeInsets.only(top: BullSpacing.lg),
        child: BullButton.primary(
          label: loc.wizardGotIt,
          uppercase: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}
