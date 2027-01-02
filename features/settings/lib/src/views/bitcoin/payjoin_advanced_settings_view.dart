import 'dart:async';

import 'package:settings_pages/settings_pages.dart' show PayjoinAdvancedPage;
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show NetworkEnv, RegtestProfile;

/// Payjoin advanced settings, on their own page (product decision
/// 2026-07-26 — not an expand/collapse section): the minimum-receive-amount
/// and session-expiry thresholds, and a read-only view of the servers
/// involved. Both thresholds are whole numbers in compact fields: the amount
/// in sats, the expiry in minutes (stored in seconds).
///
/// Fields auto-save with a debounce (no Save button, matching the autoswap
/// settings screen) so intermediate edits are not persisted.
class PayjoinAdvancedSettingsView extends StatefulWidget {
  const PayjoinAdvancedSettingsView({super.key});

  @override
  State<PayjoinAdvancedSettingsView> createState() =>
      _PayjoinAdvancedSettingsViewState();
}

class _PayjoinAdvancedSettingsViewState
    extends State<PayjoinAdvancedSettingsView> {
  static const _debounceDuration = Duration(milliseconds: 500);

  static final _minimumExpireMinutes =
      PayjoinPolicy.minimumSessionLifetime.inMinutes;
  static final _maximumExpireMinutes =
      PayjoinPolicy.maximumSessionLifetime.inMinutes;

  late final int _initialMinimum;
  late final int _initialExpiry;
  Timer? _minAmountDebounce;
  Timer? _expireDebounce;
  int? _pendingMinAmount;
  int? _pendingExpireAfterSec;
  late final SettingsCubit _settingsCubit;

  @override
  void initState() {
    super.initState();
    _settingsCubit = context.read<SettingsCubit>();
    final settings = _settingsCubit.state;
    _initialMinimum = settings.payjoinMinAmountSat;
    // Rounded: the previous screen took seconds, so a stored value is not
    // always a whole number of minutes.
    _initialExpiry =
        (settings.payjoinExpireAfterSec / Duration.secondsPerMinute).round();
  }

  @override
  void dispose() {
    _minAmountDebounce?.cancel();
    _expireDebounce?.cancel();
    final pendingMinAmount = _pendingMinAmount;
    if (pendingMinAmount != null) {
      unawaited(_settingsCubit.setPayjoinMinAmount(pendingMinAmount));
    }
    final pendingExpireAfterSec = _pendingExpireAfterSec;
    if (pendingExpireAfterSec != null) {
      unawaited(_settingsCubit.setPayjoinExpireAfterSec(pendingExpireAfterSec));
    }
    super.dispose();
  }

  void _onMinAmountChanged(int? amountSat) {
    _minAmountDebounce?.cancel();
    _pendingMinAmount = amountSat;
    if (amountSat == null) return;
    _minAmountDebounce = Timer(_debounceDuration, () {
      _pendingMinAmount = null;
      _settingsCubit.setPayjoinMinAmount(amountSat);
    });
  }

  void _onExpireChanged(int? expireMinutes) {
    _expireDebounce?.cancel();
    _pendingExpireAfterSec = null;
    if (expireMinutes == null) return;
    final expireAfterSec = expireMinutes * Duration.secondsPerMinute;
    _pendingExpireAfterSec = expireAfterSec;
    _expireDebounce = Timer(_debounceDuration, () {
      _pendingExpireAfterSec = null;
      _settingsCubit.setPayjoinExpireAfterSec(expireAfterSec);
    });
  }

  static List<Uri> _servers(BuildContext context) {
    final environment = context.select(
      (SettingsCubit cubit) => cubit.state.environment,
    );
    final regtest = environment?.networkEnv == NetworkEnv.regtest
        ? RegtestProfile.fromBuildEnvironment()?.payjoin
        : null;
    return regtest == null
        ? PayjoinConstants.serverUrls
        : [regtest.directory, regtest.relay];
  }

  @override
  Widget build(BuildContext context) => PayjoinAdvancedPage(
    onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
        ? () => Navigator.maybePop(context)
        : null,
    minimumInput: (
      initial: _initialMinimum,
      min: PayjoinPolicy.minimumAllowedAmount.value.toInt(),
      max: PayjoinPolicy.maximumAllowedAmount.value.toInt(),
      onValue: _onMinAmountChanged,
    ),
    expiryInput: (
      initial: _initialExpiry,
      min: _minimumExpireMinutes,
      max: _maximumExpireMinutes,
      onValue: _onExpireChanged,
    ),
    // Authority keeps a non-default port; the path follows when a server has one.
    servers: [
      for (final server in _servers(context))
        '${server.authority}${server.path == '/' ? '' : server.path}',
    ],
  );
}
