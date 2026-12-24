import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeDisableSheet, ExchangeSettingsNotice, ExchangeSettingsPage;
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart'
    show ExcludeFocus, Icons, ModalRoute, Offstage, Scrollable;

import '../../exchange_l10n.dart';
import '../exchange_settings_route.dart';
import '../presentation/exchange_access_settings_bloc.dart';
import '../presentation/exchange_access_settings_machine.dart';
import '../presentation/exchange_settings_copy.dart';

class ExchangeSettingsView extends StatefulWidget {
  final bool websiteOnly;
  final ExchangeSettingsGroup? initialGroup;
  final VoidCallback onBack;
  final Future<void> Function() onAuthenticate;
  final VoidCallback onSessionLostUnderAccountRoute;
  final Widget accountDeletion;
  final Future<void> Function() onOpenRecipients;
  final Future<void> Function() onOpenTransactions;
  final Future<void> Function() onOpenDefaultWallets;
  final Widget? footer;

  const ExchangeSettingsView({
    required this.websiteOnly,
    required this.onBack,
    required this.onAuthenticate,
    required this.onSessionLostUnderAccountRoute,
    required this.accountDeletion,
    required this.onOpenRecipients,
    required this.onOpenTransactions,
    required this.onOpenDefaultWallets,
    this.initialGroup,
    this.footer,
    super.key,
  });

  @override
  State<ExchangeSettingsView> createState() => _ExchangeSettingsViewState();
}

class _ExchangeSettingsViewState extends State<ExchangeSettingsView> {
  final _target = GlobalKey();
  bool _revealed = false;
  bool _confirming = false;
  bool _accountRouteOpen = false;

  @override
  void didUpdateWidget(covariant ExchangeSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialGroup != oldWidget.initialGroup) _revealed = false;
  }

  Future<void> _confirmSignOut(ExchangeAccess access) async {
    if (_confirming) return;
    final bloc = context.read<ExchangeAccessSettingsBloc>();
    final loc = context.loc;
    _confirming = true;
    try {
      final confirmed = await ExchangeDisableSheet.show(
        context,
        title: loc.exchangeAccessDisableTitle,
        message: loc.exchangeAccessDisableBody,
        cancel: loc.cancel,
        turnOff: loc.exchangeAccessDisableConfirm,
      );
      // The sheet may have been open during session invalidation. Do not
      // apply an old confirmation to a different session or access state.
      if (confirmed == true &&
          mounted &&
          !bloc.isClosed &&
          sameAccess(access, bloc.state.access)) {
        bloc.add(const AccessSettingsSignOutRequested());
      }
    } finally {
      _confirming = false;
    }
  }

  Future<void> _open(ExchangeSettingsItem item) async {
    if (_accountRouteOpen) return;
    _accountRouteOpen = true;
    try {
      await openExchangeSettingsItem(
        context,
        item,
        recipients: widget.onOpenRecipients,
        transactions: widget.onOpenTransactions,
        defaultWallets: widget.onOpenDefaultWallets,
      );
    } finally {
      _accountRouteOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<ExchangeAccessSettingsBloc>();
    return BlocConsumer<
      ExchangeAccessSettingsBloc,
      ExchangeAccessSettingsState
    >(
      listenWhen: (previous, next) {
        if (next
            case AccessSettingsWorking(
                  attempt: ExchangeAccessAttempt.signOut,
                ) ||
                AccessSettingsSucceeded(
                  attempt: ExchangeAccessAttempt.signOut,
                ) ||
                AccessSettingsFailed(attempt: ExchangeAccessAttempt.signOut)) {
          return false;
        }
        final session = previous.access.signedInSession;
        return session != null && session != next.access.signedInSession;
      },
      listener: (context, _) {
        // Account routes opened from here must not remain on screen after
        // invalidation. The merged settings screen itself can render the
        // new state in place (including after an explicit turn-off).
        if (_accountRouteOpen && ModalRoute.of(context)?.isCurrent == false) {
          widget.onSessionLostUnderAccountRoute();
        }
      },
      builder: (context, state) {
        final loc = context.loc;
        final access = state.access;
        final busy = state is AccessSettingsWorking;
        final showAccount = access.isSignedIn && !widget.websiteOnly;
        final hideDeletion = !widget.websiteOnly || !access.isSignedIn || busy;
        final canChange =
            !busy &&
            switch (access) {
              ExchangeAccessSignedIn() || ExchangeAccessSignedOut() => true,
              ExchangeAccessDisabled() => !widget.websiteOnly,
              ExchangeAccessResolving() ||
              ExchangeAccessSignOutIncomplete() ||
              ExchangeAccessUnreadable() ||
              ExchangeAccessCredentialUnreadable() ||
              ExchangeAccessExpiring() => false,
            };
        if (showAccount && widget.initialGroup != null && !_revealed) {
          _revealed = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_target.currentContext case final target?) {
              unawaited(Scrollable.ensureVisible(target));
            }
          });
        }

        final retry = (
          label: loc.exchangeTradingRetry,
          onPressed: busy
              ? null
              : () => bloc.add(const AccessSettingsRetryRequested()),
        );
        final reset = (
          label: loc.exchangeAccessReset,
          onPressed: busy ? null : () => unawaited(_confirmSignOut(access)),
        );
        final ExchangeSettingsNotice? accessNotice = switch (access) {
          ExchangeAccessResolving() => (
            message: loc.detailsLoading,
            tone: BullInfoTone.info,
            primary: null,
            secondary: null,
          ),
          ExchangeAccessSignOutIncomplete() => (
            message: loc.exchangeAccessLogoutIncomplete,
            tone: BullInfoTone.warning,
            primary: (
              label: loc.exchangeAccessRetryLogout,
              onPressed: busy
                  ? null
                  : () => bloc.add(const AccessSettingsSignOutRequested()),
            ),
            secondary: null,
          ),
          ExchangeAccessUnreadable() ||
          ExchangeAccessCredentialUnreadable() ||
          ExchangeAccessExpiring() => (
            message: switch (access) {
              ExchangeAccessCredentialUnreadable() =>
                loc.exchangeAccessCredentialUnreadable,
              ExchangeAccessExpiring() => loc.exchangeAccessExpiring,
              _ => loc.exchangeAccessUnreadable,
            },
            tone: BullInfoTone.warning,
            primary: retry,
            secondary: reset,
          ),
          ExchangeAccessDisabled() ||
          ExchangeAccessSignedOut() ||
          ExchangeAccessSignedIn() => null,
        };

        return ExchangeSettingsPage(
          title: loc.exchangeSettingsTitle,
          switchTitle: loc.exchangeAccessSettingsLabel,
          switchSubtitle: loc.exchangeAccessSettingsOnHint,
          enabled: access.isEnabled,
          onChanged: canChange
              ? (value) {
                  if (value) {
                    bloc.add(const AccessSettingsEnableRequested());
                  } else {
                    unawaited(_confirmSignOut(access));
                  }
                }
              : null,
          onBack: widget.onBack,
          notices: [
            ?accessNotice,
            if (widget.websiteOnly)
              (
                message: loc.exchangeLandingDisclaimerNotAvailable,
                tone: BullInfoTone.info,
                primary: null,
                secondary: null,
              ),
            if (busy && access is! ExchangeAccessResolving)
              (
                message: loc.detailsLoading,
                tone: BullInfoTone.info,
                primary: null,
                secondary: null,
              ),
            if (state is AccessSettingsFailed)
              (
                message: loc.settingsErrorSavingSetting,
                tone: BullInfoTone.warning,
                primary: null,
                secondary: null,
              ),
          ],
          signIn: access is ExchangeAccessSignedOut && !widget.websiteOnly
              ? (
                  label: loc.exchangeAccessSignIn,
                  onPressed: busy
                      ? null
                      : () => unawaited(widget.onAuthenticate()),
                )
              : null,
          sections: [
            if (showAccount)
              for (final group in ExchangeSettingsGroup.values)
                (
                  key: widget.initialGroup == group ? _target : null,
                  title: group.title(loc),
                  entries: [
                    for (final item in ExchangeSettingsItem.values.where(
                      (item) => item.group == group,
                    ))
                      (
                        icon: exchangeSettingsIconOf(item),
                        label: item.title(loc),
                        subtitle: item.subtitle(loc),
                        onTap: busy ? null : () => unawaited(_open(item)),
                      ),
                  ],
                ),
          ],
          // Keep the route-owned deletion widget mounted until the request
          // completes even if it invalidates the session first.
          accountActions: ExcludeFocus(
            excluding: hideDeletion,
            child: ExcludeSemantics(
              excluding: hideDeletion,
              child: Offstage(
                offstage: hideDeletion,
                child: widget.accountDeletion,
              ),
            ),
          ),
          footer: widget.footer,
        );
      },
    );
  }
}

/// Opens [item]'s screen; shared by the settings and account screens.
Future<void> openExchangeSettingsItem(
  BuildContext context,
  ExchangeSettingsItem item, {
  required Future<void> Function() recipients,
  required Future<void> Function() transactions,
  required Future<void> Function() defaultWallets,
}) => switch (item) {
  ExchangeSettingsItem.information => ExchangeSettingsRoute.accountInfo.open(
    context,
  ),
  ExchangeSettingsItem.security => ExchangeSettingsRoute.security.open(context),
  ExchangeSettingsItem.statistics => ExchangeSettingsRoute.statistics.open(
    context,
  ),
  ExchangeSettingsItem.referrals => ExchangeSettingsRoute.referrals.open(
    context,
  ),
  ExchangeSettingsItem.preferences => ExchangeSettingsRoute.preferences.open(
    context,
  ),
  ExchangeSettingsItem.secureUpload =>
    ExchangeSettingsRoute.secureFileUpload.open(context),
  ExchangeSettingsItem.recipients => recipients(),
  ExchangeSettingsItem.defaultWallets => defaultWallets(),
  ExchangeSettingsItem.transactions => transactions(),
};

IconData exchangeSettingsIconOf(ExchangeSettingsItem item) => switch (item) {
  ExchangeSettingsItem.information => Icons.account_circle_outlined,
  ExchangeSettingsItem.security => Icons.security,
  ExchangeSettingsItem.statistics => Icons.bar_chart,
  ExchangeSettingsItem.referrals => Icons.share_outlined,
  ExchangeSettingsItem.recipients => Icons.people_outline,
  ExchangeSettingsItem.defaultWallets => Icons.account_balance_wallet_outlined,
  ExchangeSettingsItem.transactions => Icons.receipt_long_outlined,
  ExchangeSettingsItem.preferences => Icons.settings_outlined,
  ExchangeSettingsItem.secureUpload => Icons.upload_file,
};
