import 'package:settings_pages/settings_pages.dart' show SettingsLocalizations;
import 'package:preferences/preferences.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart' show WizardField;
import 'package:wizard/src/domain/usecase/probe_wizard_server_usecase.dart';
import 'package:wizard/src/wizard_localizations_context.dart';
import 'package:wizard/src/presentation/bloc/wizard_bloc.dart';
import 'package:wizard/src/wizard_page.dart';
import 'package:wizard/src/wizard_branding.dart';
import 'package:wizard/src/widgets/setup_step.dart';
import 'package:wizard/src/widgets/welcome_step.dart';
import 'package:wizard/src/widgets/wizard_network_control.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullPageShell, BullText, BullTextRole;

/// Two-page wizard body rendered inside [WizardApp] pre-init: the brand
/// welcome, then the settings page. Pure UI — reads choices from the
/// surrounding [WizardBloc] and dispatches events on every user pick;
/// Continue and Skip dispatch `WizardEvent.completed()`. `initState` runs a
/// brightness probe and dispatches `WizardEvent.themeDetected` — it
/// reduces via `WizardChoices.copyWithSilent`, updating the displayed
/// theme without marking it as touched, so the user's existing setting
/// isn't clobbered when they tap Skip.
class WizardView extends StatefulWidget {
  const WizardView({
    required this.exchangeAllowed,
    required this.backgroundTasksAvailable,
    required this.branding,
    this.allowDeveloperNetwork = false,
    this.electrumProbe = ProbeWizardServerUsecase.electrum,
    this.mempoolProbe = ProbeWizardServerUsecase.mempool,
    super.key,
  });
  final bool exchangeAllowed;
  final bool backgroundTasksAvailable;
  final WizardBranding branding;
  final bool allowDeveloperNetwork;
  final WizardServerProbe electrumProbe;
  final WizardServerProbe mempoolProbe;

  @override
  State<WizardView> createState() => _WizardViewState();
}

class _WizardViewState extends State<WizardView> {
  static const Duration _pageDuration = Duration(milliseconds: 300);
  static const Curve _pageCurve = Curves.easeInOut;

  final PageController _controller = PageController();
  WizardPage _page = WizardPage.welcome;

  /// Superuser mode, unlocked on the welcome page and read by the settings
  /// step. Kept here, not in the bloc, as it only gates what is shown; the
  /// choices it leads to are in the bloc.
  bool _superuser = false;
  bool _networkConsented = false;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // The user may have allowed notifications in the system settings.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!widget.backgroundTasksAvailable) return;
        context.read<WizardBloc>().add(
          const WizardEvent.notificationsRefreshed(),
        );
      },
    );
    final c = context.read<WizardBloc>().state.choices;
    if (c.themeMode != AppThemeMode.system ||
        c.touched.contains(WizardField.themeMode)) {
      return;
    }
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final detectedTheme = brightness == Brightness.dark
        ? AppThemeMode.dark
        : AppThemeMode.light;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // `themeDetected` reduces via `copyWithSilent` — updates the
      // displayed value WITHOUT marking the field as touched, so the
      // brightness-detected value doesn't get committed to user
      // settings unless the user later confirms via the picker.
      // Critical because the wizard re-shows on every
      // `kCurrentWizardVersion` bump for existing users — their stored
      // theme would otherwise be clobbered when they tap Skip.
      context.read<WizardBloc>().add(WizardEvent.themeDetected(detectedTheme));
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _goTo(WizardPage page) => _controller.animateToPage(
    page.index,
    duration: _pageDuration,
    curve: _pageCurve,
  );

  /// The wizard offers no exchange choice: where the platform allows the
  /// exchange, finishing stages its default (on), applied only if the access
  /// was never set. Settings > Exchange is where the user changes it.
  void _confirmExchange() {
    if (!widget.exchangeAllowed) return;
    context.read<WizardBloc>().add(const WizardEvent.exchangeConfirmed());
  }

  /// Seven taps on the welcome logo unlock the superuser rows of the settings
  /// step, or lock them again and drop what they chose.
  void _toggleSuperuser() {
    final bloc = context.read<WizardBloc>();
    setState(() {
      _superuser = !_superuser;
      if (!_superuser) _networkConsented = false;
    });
    if (_superuser) return;
    bloc.add(const WizardEvent.networkPicked(null));
    bloc.add(const WizardEvent.screenPrivacyPicked(null));
    bloc.add(const WizardEvent.dataBackupPicked(null));
  }

  /// Leaving mainnet asks for consent once; cancelling keeps the previous
  /// network.
  Future<void> _pickNetwork(Environment network) async {
    final bloc = context.read<WizardBloc>();
    if (network != Environment.mainnet && !_networkConsented) {
      final accepted = await confirmDeveloperNetwork(context);
      if (!mounted || !accepted) return;
      _networkConsented = true;
    }
    bloc.add(
      WizardEvent.networkPicked(
        network == Environment.mainnet ? null : network,
      ),
    );
  }

  /// Skip keeps the defaults; Continue also asks for the notification
  /// permission where background tasks can deliver payment notifications.
  void _tryFinish({bool requestNotifications = false}) {
    _confirmExchange();
    context.read<WizardBloc>().add(
      WizardEvent.completed(requestNotifications: requestNotifications),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Block the actual app pop. The handler below intercepts the
      // gesture and steps the PageView back one page instead — except
      // on page 1, where the wizard remains open.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_controller.hasClients) return;
        if (!_page.isFirst) _goTo(WizardPage.welcome);
      },
      child: BlocBuilder<WizardBloc, WizardState>(
        buildWhen: (a, b) =>
            a.completion != b.completion || a.choices != b.choices,
        builder: (context, state) {
          if (state.completion == WizardCompletion.saveFailed) {
            return _SaveFailed(onRetry: _tryFinish);
          }
          final c = state.choices;
          final bloc = context.read<WizardBloc>();
          return IgnorePointer(
            ignoring: state.completion != WizardCompletion.idle,
            child: PageView(
              controller: _controller,
              onPageChanged: (i) =>
                  setState(() => _page = WizardPage.values[i]),
              children: [
                WelcomeStep(
                  logo: WizardNetworkControl(
                    logo: widget.branding.logo,
                    unlocked: _superuser,
                    onToggled: _toggleSuperuser,
                  ),
                  onGetStarted: () => _goTo(WizardPage.setup),
                ),
                SetupStep(
                  language: c.language,
                  defaultCurrency: c.defaultCurrency,
                  onLanguagePicked: (l) =>
                      bloc.add(WizardEvent.languagePicked(l)),
                  onCurrencyPicked: (code) =>
                      bloc.add(WizardEvent.currencyPicked(code)),
                  reporting: c.reportingConsent ?? false,
                  onReportingChanged: (value) =>
                      bloc.add(WizardEvent.consentPicked(value)),
                  statistics: c.statisticsConsent,
                  onStatisticsChanged: (value) =>
                      bloc.add(WizardEvent.statisticsConsentPicked(value)),
                  electrumServer: c.electrumServer,
                  mempoolServer: c.mempoolServer,
                  network: (c.network ?? Environment.mainnet).bitcoinNetwork,
                  electrumProbe: widget.electrumProbe,
                  mempoolProbe: widget.mempoolProbe,
                  onElectrumServerPicked: (server) => bloc.add(
                    WizardEvent.electrumServerPicked(
                      server.url,
                      server.enableSsl,
                    ),
                  ),
                  onMempoolServerPicked: (server) => bloc.add(
                    WizardEvent.mempoolServerPicked(
                      server.url,
                      server.enableSsl,
                    ),
                  ),
                  onBack: () => _goTo(WizardPage.welcome),
                  onSkip: _tryFinish,
                  onContinue: () => _tryFinish(
                    requestNotifications:
                        widget.backgroundTasksAvailable && c.backgroundTasks,
                  ),
                  superuserOptions: _superuser
                      ? WizardSuperuserOptions(
                          title: context.loc.wizardSuperuserSection,
                          screenPrivacy: c.screenPrivacy,
                          onScreenPrivacyPicked: (value) =>
                              bloc.add(WizardEvent.screenPrivacyPicked(value)),
                          network: c.network ?? Environment.mainnet,
                          onNetworkPicked: _pickNetwork,
                          dataBackup: c.dataBackup,
                          onDataBackupPicked: (value) =>
                              bloc.add(WizardEvent.dataBackupPicked(value)),
                          dataBackupTitle: context.loc.wizardDataBackupTitle,
                          dataBackupDetail: context.loc.wizardDataBackupDetail,
                          allowDeveloperNetwork: widget.allowDeveloperNetwork,
                        )
                      : null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Saving the choices failed: the user retries from here.
class _SaveFailed extends StatelessWidget {
  const _SaveFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => BullPageShell(
    scrollable: false,
    body: Center(
      child: Semantics(
        liveRegion: true,
        child: BullText(
          context.loc.wizardSaveFailed,
          role: BullTextRole.subtitle,
          textAlign: TextAlign.center,
        ),
      ),
    ),
    footerActions: [
      BullButton.primary(
        label: SettingsLocalizations.of(context).statisticsConsentRetry,
        uppercase: true,
        onPressed: onRetry,
      ),
    ],
  );
}
