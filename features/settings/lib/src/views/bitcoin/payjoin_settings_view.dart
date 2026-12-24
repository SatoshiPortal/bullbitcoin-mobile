import 'package:receive/receive.dart' show PayjoinDisclaimerDialog;
import 'package:settings_pages/settings_pages.dart'
    show PayjoinSettingsPage, PayjoinSwitchData;
import 'package:settings/src/l10n.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/presentation/settings_failure_l10n.dart';

import '../../settings_route.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_payjoin/bull_payjoin.dart' show PayjoinAction;
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:go_router/go_router.dart';

/// Payjoin settings: one switch per action, payments with other users
/// (sending on, receiving off by default) and exchange orders (on by
/// default), a row that re-opens
/// the one-time disclaimer pop-up, and a row navigating to the advanced
/// settings page (minimum amount, session expiry, servers). The disclaimer
/// shows automatically the first time receiving from users is turned on (see
/// [PayjoinDisclaimerDialog]).
class PayjoinSettingsView extends StatefulWidget {
  const PayjoinSettingsView({super.key});

  @override
  State<PayjoinSettingsView> createState() => _PayjoinSettingsViewState();
}

class _PayjoinSettingsViewState extends State<PayjoinSettingsView> {
  bool _updating = false;

  Future<void> _setPayjoinEnabled(PayjoinAction action, bool enabled) async {
    if (_updating) return;
    setState(() => _updating = true);

    final cubit = context.read<SettingsCubit>();
    final result = await cubit.togglePayjoinEnabled(
      action,
      enabled,
      requestConsent: () async {
        if (!mounted) return false;
        return PayjoinDisclaimerDialog.show(context);
      },
    );
    result.fold((_) {}, (failure) {
      log.warning(
        'Failed to update Payjoin from settings: ${failure.logMessage}',
      );
      if (mounted) {
        BullSnackBar.show(context, message: failure.toTranslated(context));
      }
    });

    if (mounted) setState(() => _updating = false);
  }

  PayjoinSwitchData _switchData(String label, PayjoinAction action) {
    final isEnabled = context.select(
      (SettingsCubit cubit) => cubit.state.isPayjoinEnabled(action),
    );
    final isLoaded = context.select(
      (SettingsCubit cubit) => cubit.state.payjoinPolicy != null,
    );
    return (
      label: label,
      enabled: isEnabled,
      onChanged: _updating || !isLoaded
          ? null
          : (enabled) => _setPayjoinEnabled(action, enabled),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAnyEnabled = context.select(
      (SettingsCubit cubit) => cubit.state.isAnyPayjoinEnabled,
    );

    final loc = context.loc;
    return PayjoinSettingsPage(
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      title: loc.settingsPayjoinTitle,
      usersTitle: loc.settingsPayjoinUsersSection,
      exchangeTitle: loc.settingsPayjoinExchangeSection,
      users: [
        _switchData(loc.settingsPayjoinSendLabel, PayjoinAction.send),
        _switchData(loc.settingsPayjoinReceiveLabel, PayjoinAction.receive),
      ],
      exchange: [
        _switchData(loc.settingsPayjoinBuyLabel, PayjoinAction.buy),
        _switchData(loc.settingsPayjoinSellLabel, PayjoinAction.sell),
      ],
      disclaimerLabel: loc.settingsPayjoinDisclaimerRowLabel,
      onDisclaimer: () async {
        await PayjoinDisclaimerDialog.show(context);
      },
      advancedLabel: loc.settingsPayjoinAdvancedTitle,
      onAdvanced: isAnyEnabled
          ? () => context.pushNamed(
              SettingsRoute.payjoinAdvancedSettings.routeName,
            )
          : null,
    );
  }
}
