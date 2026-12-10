import 'package:bull_ui/pages.dart';

import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../exchange_l10n.dart';
import '../../presentation/exchange_access_settings_bloc.dart';
import '../../presentation/exchange_access_settings_machine.dart';

enum _AccessView { controls, signOutIncomplete, unreadable, expiring }

_AccessView _viewOf(ExchangeAccess access) => switch (access) {
  ExchangeAccessResolving() ||
  ExchangeAccessDisabled() ||
  ExchangeAccessSignedOut() ||
  ExchangeAccessSignedIn() => _AccessView.controls,
  ExchangeAccessSignOutIncomplete() => _AccessView.signOutIncomplete,
  ExchangeAccessUnreadable() ||
  ExchangeAccessCredentialUnreadable() => _AccessView.unreadable,
  ExchangeAccessExpiring() => _AccessView.expiring,
};

class ExchangeAccessSettingsScreen extends StatelessWidget {
  const ExchangeAccessSettingsScreen({
    required this.onBack,
    required this.onAuthenticate,
    required this.onOpenAccount,
    required this.onDisabled,
    required this.activationAllowed,
    required this.description,
    this.footer,
    super.key,
  });
  final VoidCallback onBack;
  final Future<void> Function() onAuthenticate;
  final VoidCallback onOpenAccount;
  final VoidCallback onDisabled;
  final bool activationAllowed;
  final String description;

  /// Host-provided entries listed below the access controls.
  final Widget? footer;

  Future<bool> _confirmLogout(BuildContext context) async =>
      await BullBottomSheet.show<bool>(
        context: context,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BullText(
                context.loc.exchangeAccessDisableTitle,
                style: context.bullType.title,
              ),
              const Gap(16),
              BullText(
                context.loc.exchangeAccessDisableBody,
                style: context.bullType.body,
              ),
              const Gap(16),
              BullButton.primary(
                label: context.loc.exchangeAccessDisableConfirm,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ),
      ) ??
      false;

  void _followUp(ExchangeAccessSettingsState state) {
    if (state case AccessSettingsSucceeded(:final attempt, :final access)) {
      switch (attempt) {
        case ExchangeAccessAttempt.enable:
          if (access is ExchangeAccessSignedOut) unawaited(onAuthenticate());
        case ExchangeAccessAttempt.signOut:
          onDisabled();
        case ExchangeAccessAttempt.retry:
          break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<ExchangeAccessSettingsBloc>();
    Future<void> confirmSignOut() async {
      if (await _confirmLogout(context) && !bloc.isClosed) {
        bloc.add(const AccessSettingsSignOutRequested());
      }
    }

    return BlocConsumer<
      ExchangeAccessSettingsBloc,
      ExchangeAccessSettingsState
    >(
      listenWhen: (_, next) => next is AccessSettingsSucceeded,
      listener: (_, state) => _followUp(state),
      builder: (context, state) {
        final access = state.access;
        final busy = state is AccessSettingsWorking;
        final view = _viewOf(access);
        return ExchangeAccessPage(
          settingsTitle: context.loc.exchangeAccessSettingsTitle,
          settingsLabel: context.loc.exchangeAccessSettingsLabel,
          settingsOnHint: context.loc.exchangeAccessSettingsOnHint,
          settingsOffHint: context.loc.exchangeAccessSettingsOffHint,
          logoutIncomplete: context.loc.exchangeAccessLogoutIncomplete,
          retryLogout: context.loc.exchangeAccessRetryLogout,
          expiring: context.loc.exchangeAccessExpiring,
          unreadable: context.loc.exchangeAccessUnreadable,
          exchangeTradingRetry: context.loc.exchangeTradingRetry,
          reset: context.loc.exchangeAccessReset,
          settingsErrorSavingSetting: context.loc.settingsErrorSavingSetting,
          settingsAccountSettingsTitle:
              context.loc.settingsAccountSettingsTitle,
          signIn: context.loc.exchangeAccessSignIn,
          showControls: view == _AccessView.controls,
          showIncomplete: view == _AccessView.signOutIncomplete,
          showUnreadable: view == _AccessView.unreadable,
          showExpiring: view == _AccessView.expiring,
          showError: state is AccessSettingsFailed,
          signedIn: access.isSignedIn,
          enabled: access.isEnabled,
          busy: busy,
          activationAllowed: activationAllowed,
          canChange: !busy && access is! ExchangeAccessResolving,
          onBack: onBack,
          onRetrySignOut: () =>
              bloc.add(const AccessSettingsSignOutRequested()),
          onRetry: () => bloc.add(const AccessSettingsRetryRequested()),
          onReset: confirmSignOut,
          onOpenAccount: onOpenAccount,
          onAuthenticate: onAuthenticate,
          onChanged: (value) async {
            if (value) {
              bloc.add(const AccessSettingsEnableRequested());
            } else {
              await confirmSignOut();
            }
          },
          description: description,
          footer: footer,
        );
      },
    );
  }
}
