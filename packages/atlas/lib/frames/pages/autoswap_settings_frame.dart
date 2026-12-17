import 'dart:async';

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show AssetImage, StatefulBuilder;
import 'package:primitives/primitives.dart';

class AutoSwapSettingsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const AutoSwapSettingsFrame({required this.entry, super.key});

  @override
  State<AutoSwapSettingsFrame> createState() => _AutoSwapSettingsFrameState();
}

class _AutoSwapSettingsFrameState extends State<AutoSwapSettingsFrame> {
  static const _minimumSats = 50000;
  static const _maximumFeePercent = 10;
  bool _enabled = true;
  bool _btc = false;
  String _target = '50000';
  String _maximum = '150000';
  String _fee = '1.5';
  String _wallet = 'savings';
  bool _feeTooHigh = false;
  Timer? _feeValidation;

  static String _convert(String raw, {required bool toBtc}) {
    if (raw.isEmpty) return raw;
    return toBtc
        ? ConvertAmount.satsToBtc(int.tryParse(raw) ?? 0).toString()
        : ConvertAmount.btcToSats(double.tryParse(raw) ?? 0).toString();
  }

  String _balanceInput(String raw) => _btc ? raw : _digitsOnly(raw);

  static String _digitsOnly(String raw) => raw.replaceAll(RegExp(r'[^\d]'), '');

  BitcoinUnit get _bitcoinUnit => _btc ? BitcoinUnit.btc : BitcoinUnit.sats;

  BigInt _sats(String value) =>
      Sats.tryParseBitcoin(value, _bitcoinUnit)?.value ?? BigInt.zero;

  void _validateFeeAfterEdit(
    BuildContext context,
    void Function(VoidCallback) refresh,
  ) {
    _feeValidation?.cancel();
    if ((double.tryParse(_fee) ?? 0) <= _maximumFeePercent) return;
    _feeValidation = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || !context.mounted || !_enabled) return;
      final target = _sats(_target);
      // The app validates balances before attempting to save the fee limit.
      if (target < BigInt.from(_minimumSats) ||
          _sats(_maximum) < target * BigInt.two) {
        return;
      }
      refresh(() => _feeTooHigh = true);
    });
  }

  @override
  void dispose() {
    _feeValidation?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final unit = _btc ? 'BTC' : 'sats';
        final target = _sats(_target);
        final trigger = _sats(_maximum);
        final targetTooLow =
            target > BigInt.zero && target < BigInt.from(_minimumSats);
        final triggerTooLow =
            target > BigInt.zero &&
            trigger > BigInt.zero &&
            trigger < target * BigInt.two;
        void toggleUnit() => setPageState(() {
          _btc = !_btc;
          _target = _convert(_target, toBtc: _btc);
          _maximum = _convert(_maximum, toBtc: _btc);
        });
        return AutoSwapSettingsPage(
          title: 'Auto Swap Settings',
          doneLabel: 'Done',
          loading: false,
          enabled: _enabled,
          enabledLabel: 'Enable Auto Swap',
          onEnabledChanged: (value) {
            setPageState(() => _enabled = value);
            if (value) _validateFeeAfterEdit(context, setPageState);
          },
          targetBalance: (
            label: 'Target Instant Wallet Balance',
            value: _target,
            unit: unit,
            onToggleUnit: toggleUnit,
            error: targetTooLow
                ? 'Minimum balance threshold is ${_btc ? ConvertAmount.satsToBtc(_minimumSats) : _minimumSats} $unit'
                : null,
            description: 'Your instant payment wallet balance will return to this target balance after an autoswap.',
            focusNode: null,
            onChanged: (value) {
              setPageState(() => _target = _balanceInput(value));
              _validateFeeAfterEdit(context, setPageState);
            },
          ),
          triggerBalance: (
            label: 'Maximum Instant Wallet Balance',
            value: _maximum,
            unit: unit,
            onToggleUnit: toggleUnit,
            error: triggerTooLow
                ? 'Maximum balance must be at least 2x the target balance'
                : null,
            description: 'Autoswap will trigger when your balance goes above this maximum balance.',
            focusNode: null,
            onChanged: (value) {
              setPageState(() => _maximum = _balanceInput(value));
              _validateFeeAfterEdit(context, setPageState);
            },
          ),
          maximumFee: (
            label: 'Max Swap Fee',
            value: _fee,
            unit: '%',
            onToggleUnit: null,
            error: _feeTooHigh
                ? 'Maximum fee threshold is $_maximumFeePercent%'
                : null,
            description: 'If total swap fee is above the set percentage, the auto-swap will be blocked',
            focusNode: null,
            onChanged: (value) {
              setPageState(() {
                _fee = _digitsOnly(value);
                _feeTooHigh = false;
              });
              _validateFeeAfterEdit(context, setPageState);
            },
          ),
          wallet: (
            label: 'Recipient Bitcoin Wallet',
            requiredLabel: _enabled ? '*' : null,
            value: _wallet,
            items: const [
              (
                value: 'savings',
                label: 'Secure Bitcoin',
                logo: AssetImage('assets/logos/bitcoin.png'),
              ),
              (
                value: 'reserve',
                label: 'Bitcoin Reserve',
                logo: AssetImage('assets/logos/bitcoin.png'),
              ),
            ],
            hint: _enabled
                ? 'Select a Bitcoin wallet *'
                : 'Select a Bitcoin wallet',
            validator: _enabled
                ? (value) => value == null ? 'Select a Bitcoin wallet *' : null
                : null,
            description: 'Choose which Bitcoin wallet will receive the transferred funds (required)',
            descriptionIsError: false,
            onChanged: (value) => setPageState(() => _wallet = value),
          ),
        );
      },
    ),
  );
}
