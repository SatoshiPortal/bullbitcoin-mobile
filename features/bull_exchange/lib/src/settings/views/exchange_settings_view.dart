import 'package:bull_ui/pages.dart';

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../exchange_l10n.dart';
import '../../exchange_landing_navigation.dart';
import '../exchange_settings_route.dart';
import '../widgets/not_logged_in_bottom_sheet.dart';

class ExchangeSettingsView extends StatefulWidget {
  const ExchangeSettingsView({
    required this.websiteOnly,
    required this.onOpenRecipients,
    required this.onOpenTransactions,
    required this.onOpenDefaultWallets,
    required this.onOpenExchange,
    required this.isLoggedIn,
    required this.sessionChanges,
    required this.title,
    required this.signedOutMessage,
    required this.buildAccountActions,
    super.key,
  });

  /// iOS without superuser: only the account actions are shown.
  final bool websiteOnly;
  final VoidCallback onOpenRecipients;
  final VoidCallback onOpenTransactions;
  final VoidCallback onOpenDefaultWallets;
  final VoidCallback onOpenExchange;
  final bool Function() isLoggedIn;
  final Stream<bool> Function() sessionChanges;
  final String Function(BuildContext) title;
  final String Function(BuildContext) signedOutMessage;
  final Widget Function(
    bool showDeleteAccount,
    Widget Function(List<ExchangeSettingsEntry>?) builder,
  )
  buildAccountActions;

  @override
  State<ExchangeSettingsView> createState() => _ExchangeSettingsViewState();
}

class _ExchangeSettingsViewState extends State<ExchangeSettingsView> {
  late bool _loggedIn;
  StreamSubscription<bool>? _session;

  @override
  void initState() {
    super.initState();
    _loggedIn = widget.isLoggedIn();
    _session = widget.sessionChanges().listen((isLoggedIn) {
      if (!mounted || _loggedIn == isLoggedIn) return;
      final signedOut = _loggedIn && !isLoggedIn;
      setState(() => _loggedIn = isLoggedIn);
      if (signedOut) BullExchangeNavigation.goToLanding(context);
    });
  }

  @override
  void dispose() {
    _session?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) {
        final isLoggedIn = _loggedIn;
        void openWhenLoggedIn(VoidCallback open) {
          if (isLoggedIn) {
            open();
          } else {
            NotLoggedInBottomSheet.show(
              context,
              message: widget.signedOutMessage(context),
              onSignIn: widget.onOpenExchange,
            );
          }
        }

        void pushWhenLoggedIn(ExchangeSettingsRoute route) =>
            openWhenLoggedIn(() => context.pushNamed(route.name));

        return widget.buildAccountActions(
          widget.websiteOnly,
          (actions) => ExchangeSettingsPage(
            title: widget.title(context),
            accountActions: actions,
            entries: [
              if (!widget.websiteOnly) ...[
                (
                  action: ExchangeSettingsAction.accountInformation,
                  label: context.loc.exchangeSettingsAccountInformationTitle,
                  onTap: () =>
                      pushWhenLoggedIn(ExchangeSettingsRoute.accountInfo),
                ),
                (
                  action: ExchangeSettingsAction.security,
                  label: context.loc.exchangeSettingsSecuritySettingsTitle,
                  onTap: () => pushWhenLoggedIn(ExchangeSettingsRoute.security),
                ),
                (
                  action: ExchangeSettingsAction.recipients,
                  label: context.loc.exchangeSettingsRecipientsTitle,
                  onTap: () => openWhenLoggedIn(widget.onOpenRecipients),
                ),
                (
                  action: ExchangeSettingsAction.transactions,
                  label: context.loc.exchangeSettingsTransactionsTitle,
                  onTap: () => openWhenLoggedIn(widget.onOpenTransactions),
                ),
                (
                  action: ExchangeSettingsAction.defaultWallets,
                  label: context.loc.exchangeBitcoinWalletsTitle,
                  onTap: () => openWhenLoggedIn(widget.onOpenDefaultWallets),
                ),
                (
                  action: ExchangeSettingsAction.appPreferences,
                  label: context.loc.settingsAppSettingsTitle,
                  onTap: () =>
                      pushWhenLoggedIn(ExchangeSettingsRoute.preferences),
                ),
                (
                  action: ExchangeSettingsAction.secureUpload,
                  label: context.loc.exchangeFileUploadTitle,
                  onTap: () =>
                      pushWhenLoggedIn(ExchangeSettingsRoute.secureFileUpload),
                ),
                (
                  action: ExchangeSettingsAction.statistics,
                  label: context.loc.exchangeStatisticsTitle,
                  onTap: () =>
                      pushWhenLoggedIn(ExchangeSettingsRoute.statistics),
                ),
                (
                  action: ExchangeSettingsAction.referrals,
                  label: context.loc.exchangeSettingsReferralsTitle,
                  onTap: () =>
                      pushWhenLoggedIn(ExchangeSettingsRoute.referrals),
                ),
                if (!isLoggedIn)
                  (
                    action: ExchangeSettingsAction.signIn,
                    label: context.loc.exchangeSettingsLogInTitle,
                    onTap: () => BullExchangeNavigation.goToLanding(context),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}
