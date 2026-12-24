import 'dart:async';

import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountOverviewPage, ExchangeDisableSheet;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../exchange_l10n.dart';
import '../presentation/account_info_cubit.dart';
import '../presentation/exchange_access_settings_bloc.dart';
import '../presentation/exchange_access_settings_machine.dart';
import '../presentation/exchange_settings_copy.dart';
import 'account_info_view.dart' show exchangeVerification;
import 'exchange_settings_view.dart'
    show exchangeSettingsIconOf, openExchangeSettingsItem;

/// Prototype `ex-account`: who is signed in, the account's screens, and
/// Log out. Opened from the person icon on the Exchange home.
class ExchangeAccountView extends StatefulWidget {
  final Future<void> Function() onOpenRecipients;
  final Future<void> Function() onOpenTransactions;
  final Future<void> Function() onOpenDefaultWallets;

  /// Leaves the account once it is signed out.
  final VoidCallback onLoggedOut;

  const ExchangeAccountView({
    required this.onOpenRecipients,
    required this.onOpenTransactions,
    required this.onOpenDefaultWallets,
    required this.onLoggedOut,
    super.key,
  });

  /// The rows, in the prototype's order.
  static const items = [
    ExchangeSettingsItem.security,
    ExchangeSettingsItem.recipients,
    ExchangeSettingsItem.transactions,
    ExchangeSettingsItem.defaultWallets,
    ExchangeSettingsItem.preferences,
    ExchangeSettingsItem.secureUpload,
    ExchangeSettingsItem.statistics,
    ExchangeSettingsItem.referrals,
  ];

  @override
  State<ExchangeAccountView> createState() => _ExchangeAccountViewState();
}

class _ExchangeAccountViewState extends State<ExchangeAccountView> {
  bool _opening = false;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    unawaited(context.read<AccountInfoCubit>().loadAccountInfo());
  }

  Future<void> _open(ExchangeSettingsItem item) async {
    if (_opening) return;
    _opening = true;
    try {
      await openExchangeSettingsItem(
        context,
        item,
        recipients: widget.onOpenRecipients,
        transactions: widget.onOpenTransactions,
        defaultWallets: widget.onOpenDefaultWallets,
      );
    } finally {
      _opening = false;
    }
  }

  Future<void> _confirmLogOut() async {
    if (_confirming) return;
    final bloc = context.read<ExchangeAccessSettingsBloc>();
    final loc = context.loc;
    _confirming = true;
    try {
      final confirmed = await ExchangeDisableSheet.show(
        context,
        title: loc.exchangeLogOutTitle,
        message: loc.exchangeLogOutBody,
        cancel: loc.cancel,
        turnOff: loc.exchangeLogOut,
      );
      if (confirmed == true && mounted && !bloc.isClosed) {
        bloc.add(const AccessSettingsSignOutRequested());
      }
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final access = context.watch<ExchangeAccessSettingsBloc>().state;
    final busy = access is AccessSettingsWorking;
    final account = context.watch<AccountInfoCubit>().state;
    final info = account.accountInfo;
    final logOutFailed =
        access is AccessSettingsFailed &&
        access.attempt == ExchangeAccessAttempt.signOut;
    return BlocListener<
      ExchangeAccessSettingsBloc,
      ExchangeAccessSettingsState
    >(
      listenWhen: (_, next) =>
          next is AccessSettingsSucceeded &&
          next.attempt == ExchangeAccessAttempt.signOut,
      listener: (_, _) => widget.onLoggedOut(),
      child: ExchangeAccountOverviewPage(
        info: info == null
            ? null
            : (
                userNumber: info.userNumber.toString(),
                verification: exchangeVerification(info.verificationLevel),
                email: info.email,
                firstName: info.firstName,
                lastName: info.lastName,
              ),
        loading: account.isLoading,
        logOutFailed: logOutFailed,
        onBack: () => Navigator.of(context).pop(),
        onProfile: busy
            ? null
            : () => unawaited(_open(ExchangeSettingsItem.information)),
        onLogOut: () {
          if (!busy) unawaited(_confirmLogOut());
        },
        rows: [
          for (final item in ExchangeAccountView.items)
            (
              icon: exchangeSettingsIconOf(item),
              label: item.title(loc),
              subtitle: null,
              onTap: busy ? null : () => unawaited(_open(item)),
            ),
        ],
      ),
    );
  }
}
