import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart' show BullInputText;

/// Payjoin advanced settings, on their own page (product decision
/// 2026-07-26 — not an expand/collapse section): the minimum-receive-amount
/// and session-expiry thresholds, and a read-only view of the servers
/// involved. Both thresholds are whole numbers in compact fields: the amount
/// in sats, the expiry in minutes (stored in seconds).
///
/// Fields auto-save with a debounce (no Save button, matching the autoswap
/// settings screen — and so typing `86400` doesn't persist `86`, `864` and
/// `8640` as transiently live settings on the way). They are seeded from the
/// persisted value exactly once in [initState] — deliberately NOT re-synced
/// from [SettingsCubit] on every rebuild, so navigating away and back can
/// never reset a custom value the user already typed. Note the controller +
/// `value:` mirror handed to [BullInputText]: its didUpdateWidget resyncs the
/// text when `value` diverges from the controller, so `value` must always be
/// read from the controller itself at build time — never from a stale
/// snapshot.
class PayjoinAdvancedSettingsScreen extends StatefulWidget {
  const PayjoinAdvancedSettingsScreen({super.key});

  @override
  State<PayjoinAdvancedSettingsScreen> createState() =>
      _PayjoinAdvancedSettingsScreenState();
}

class _PayjoinAdvancedSettingsScreenState
    extends State<PayjoinAdvancedSettingsScreen> {
  static const _debounceDuration = Duration(milliseconds: 500);

  static final _minimumExpireMinutes =
      PayjoinPolicy.minimumSessionLifetime.inMinutes;
  static final _maximumExpireMinutes =
      PayjoinPolicy.maximumSessionLifetime.inMinutes;

  late final TextEditingController _minAmountController;
  late final TextEditingController _expireController;
  final FocusNode _minAmountNode = FocusNode();
  final FocusNode _expireNode = FocusNode();
  Timer? _minAmountDebounce;
  Timer? _expireDebounce;
  int? _pendingMinAmount;
  int? _pendingExpireAfterSec;
  String? _minAmountError;
  String? _expireError;
  late final SettingsCubit _settingsCubit;

  @override
  void initState() {
    super.initState();
    _settingsCubit = context.read<SettingsCubit>();
    final settings = _settingsCubit.state;
    _minAmountController = TextEditingController(
      text: settings.payjoinMinAmountSat.toString(),
    );
    _expireController = TextEditingController(
      // Rounded: the previous screen took seconds, so a stored value is not
      // always a whole number of minutes.
      text: (settings.payjoinExpireAfterSec / Duration.secondsPerMinute)
          .round()
          .toString(),
    );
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
    _minAmountController.dispose();
    _expireController.dispose();
    _minAmountNode.dispose();
    _expireNode.dispose();
    super.dispose();
  }

  void _onMinAmountChanged(String value) {
    _minAmountDebounce?.cancel();
    _pendingMinAmount = null;
    // An empty field is "still typing", not an invalid value: clear any
    // error and don't persist anything.
    if (value.isEmpty) {
      setState(() => _minAmountError = null);
      return;
    }
    final amountSat = int.tryParse(value);
    if (amountSat == null ||
        amountSat < PayjoinPolicy.minimumAllowedAmount.value.toInt() ||
        amountSat > PayjoinPolicy.maximumAllowedAmount.value.toInt()) {
      setState(
        () => _minAmountError = context.loc.settingsPayjoinMinAmountRangeError(
          PayjoinPolicy.minimumAllowedAmount.value.toInt(),
          PayjoinPolicy.maximumAllowedAmount.value.toInt(),
        ),
      );
      return;
    }
    setState(() => _minAmountError = null);
    _pendingMinAmount = amountSat;
    _minAmountDebounce = Timer(_debounceDuration, () {
      _pendingMinAmount = null;
      _settingsCubit.setPayjoinMinAmount(amountSat);
    });
  }

  void _onExpireChanged(String value) {
    _expireDebounce?.cancel();
    _pendingExpireAfterSec = null;
    if (value.isEmpty) {
      setState(() => _expireError = null);
      return;
    }
    final expireMinutes = int.tryParse(value);
    if (expireMinutes == null ||
        expireMinutes < _minimumExpireMinutes ||
        expireMinutes > _maximumExpireMinutes) {
      setState(
        () => _expireError = context.loc.settingsPayjoinExpireMinutesRangeError(
          _minimumExpireMinutes,
          _maximumExpireMinutes,
        ),
      );
      return;
    }
    final expireAfterSec = expireMinutes * Duration.secondsPerMinute;
    setState(() => _expireError = null);
    _pendingExpireAfterSec = expireAfterSec;
    _expireDebounce = Timer(_debounceDuration, () {
      _pendingExpireAfterSec = null;
      _settingsCubit.setPayjoinExpireAfterSec(expireAfterSec);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return PayjoinAdvancedView(
      title: loc.settingsPayjoinAdvancedTitle,
      doneLabel: loc.doneButton,
      minimum: (
        title: loc.settingsPayjoinMinAmountTitle,
        description: loc.settingsPayjoinMinAmountDescription,
        error: _minAmountError,
        field: BullInputText(
          value: _minAmountController.text,
          controller: _minAmountController,
          focusNode: _minAmountNode,
          semanticLabel: loc.settingsPayjoinMinAmountTitle,
          digitsOnly: true,
          suffixText: loc.settingsPayjoinSatsUnit,
          onChanged: _onMinAmountChanged,
        ),
      ),
      expiry: (
        title: loc.settingsPayjoinExpireTitle,
        description: loc.settingsPayjoinExpireMinutesDescription,
        error: _expireError,
        field: BullInputText(
          value: _expireController.text,
          controller: _expireController,
          focusNode: _expireNode,
          semanticLabel: loc.settingsPayjoinExpireTitle,
          digitsOnly: true,
          suffixText: loc.settingsPayjoinMinutesUnit,
          onChanged: _onExpireChanged,
        ),
      ),
      serversTitle: loc.settingsPayjoinServersTitle,
      servers: [
        for (final server in PayjoinConstants.serverUrls) server.toString(),
      ],
    );
  }
}
