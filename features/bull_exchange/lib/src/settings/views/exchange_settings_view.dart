import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeDisableSheet,
        ExchangeSettingsNotice,
        ExchangeSettingsPage,
        ExchangeSettingsProfile;
import 'package:exchange/exchange.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart'
    show ExcludeFocus, Icons, ModalRoute, Offstage, Scrollable;

import '../../exchange_l10n.dart';
import '../exchange_settings_route.dart';
import '../presentation/account_info_cubit.dart';
import '../presentation/exchange_access_settings_bloc.dart';
import '../presentation/exchange_access_settings_machine.dart';
import '../presentation/exchange_settings_copy.dart';
import 'account_info_view.dart' show exchangeVerification;

class ExchangeSettingsView extends StatefulWidget {
  final bool websiteOnly;
  final ExchangeSettingsGroup? initialGroup;
  final VoidCallback onBack;
  final Future<void> Function() onAuthenticate;
  final VoidCallback onSessionLostUnderAccountRoute;
  final VoidCallback onSessionLostOnPage;
  final AccountInfoCubit Function() createAccountInfo;
  final Widget accountDeletion;
  final Future<void> Function() onOpenRecipients;
  final Future<void> Function() onOpenTransactions;
  final Future<void> Function() onOpenDefaultWallets;

  const ExchangeSettingsView({
    required this.websiteOnly,
    required this.onBack,
    required this.onAuthenticate,
    required this.onSessionLostUnderAccountRoute,
    required this.onSessionLostOnPage,
    required this.createAccountInfo,
    required this.accountDeletion,
    required this.onOpenRecipients,
    required this.onOpenTransactions,
    required this.onOpenDefaultWallets,
    this.initialGroup,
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

  Future<void> _confirmSignOut(
    ExchangeAccess access, {
    bool reset = false,
  }) async {
    if (_confirming) return;
    final bloc = context.read<ExchangeAccessSettingsBloc>();
    _confirming = true;
    try {
      final confirmed = await (reset
          ? ExchangeDisableSheet.showReset(context)
          : ExchangeDisableSheet.showLogOut(context));
      if (confirmed == true && mounted && !bloc.isClosed) {
        bloc.add(
          reset
              ? AccessSettingsDisableRequested(access)
              : AccessSettingsSignOutRequested(access),
        );
      }
    } finally {
      _confirming = false;
    }
  }

  Future<void> _open(ExchangeSettingsItem item) async {
    if (_accountRouteOpen) return;
    _accountRouteOpen = true;
    try {
      await _openExchangeSettingsItem(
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
      listenWhen: (previous, next) =>
          previous.access.isSignedIn &&
          previous.access.signedInSession != next.access.signedInSession,
      listener: (context, state) {
        // Account routes opened from here must not remain on screen after
        // invalidation. The merged settings screen itself can render the
        // new state in place (including after an explicit turn-off).
        final managed = switch (state) {
          AccessSettingsWorking(
            attempt: ExchangeAccessAttempt.signOut ||
                ExchangeAccessAttempt.disable,
          ) =>
            true,
          _ => false,
        };
        if (!managed &&
            _accountRouteOpen &&
            ModalRoute.of(context)?.isCurrent == false) {
          widget.onSessionLostUnderAccountRoute();
        } else if (!state.access.isSignedIn) {
          widget.onSessionLostOnPage();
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
              ExchangeAccessSignedOut() => true,
              ExchangeAccessDisabled() => !widget.websiteOnly,
              ExchangeAccessResolving() ||
              ExchangeAccessSignedIn() ||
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
          onPressed: busy
              ? null
              : () => unawaited(_confirmSignOut(access, reset: true)),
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
                  : () => bloc.add(const AccessSettingsRetryRequested()),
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
          showSwitch: !access.isSignedIn,
          showSwitchHint: !widget.websiteOnly,
          enabled: access.isEnabled,
          onChanged: canChange
              ? (value) {
                  if (value) {
                    bloc.add(const AccessSettingsEnableRequested());
                  } else {
                    bloc.add(AccessSettingsDisableRequested(access));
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
          logOut: access.isSignedIn
              ? (
                  label: loc.exchangeLogOut,
                  onPressed: busy
                      ? null
                      : () => unawaited(_confirmSignOut(access)),
                )
              : null,
          profile: switch (access.signedInSession) {
            final session? when showAccount => BlocProvider(
              key: ValueKey(session),
              create: (_) {
                final cubit = widget.createAccountInfo();
                unawaited(cubit.loadAccountInfo());
                return cubit;
              },
              child: _AccountProfile(
                onTap: busy
                    ? null
                    : () => unawaited(_open(ExchangeSettingsItem.information)),
              ),
            ),
            _ => null,
          },
          sections: [
            if (showAccount)
              for (final group in ExchangeSettingsGroup.values)
                (
                  key: widget.initialGroup == group ? _target : null,
                  title: group.title(loc),
                  entries: [
                    for (final item in ExchangeSettingsItem.values.where(
                      (item) =>
                          item.group == group &&
                          item != ExchangeSettingsItem.information,
                    ))
                      (
                        icon: _exchangeSettingsIconOf(item),
                        label: item.title(loc),
                        subtitle: item == ExchangeSettingsItem.security
                            ? item.subtitle(loc)
                            : null,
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
        );
      },
    );
  }
}

final class _AccountProfile extends StatelessWidget {
  final VoidCallback? onTap;

  const _AccountProfile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AccountInfoCubit>().state;
    final info = state.accountInfo;
    return ExchangeSettingsProfile(
      name: info == null ? null : '${info.firstName} ${info.lastName}'.trim(),
      userNumber: info?.userNumber.toString(),
      verification: info == null
          ? null
          : exchangeVerification(info.verificationLevel),
      loading: info == null && state.isLoading,
      onTap: onTap,
    );
  }
}

Future<void> _openExchangeSettingsItem(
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

IconData _exchangeSettingsIconOf(ExchangeSettingsItem item) => switch (item) {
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
