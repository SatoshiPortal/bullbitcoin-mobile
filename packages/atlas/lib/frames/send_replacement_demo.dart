import 'package:bull_ui/pages.dart' show ReplaceByFeeOptionsData;
import 'package:material_ui/material_ui.dart' show VoidCallback;

/// An offline replacement example with fixed fees and no broadcast service.
final class SendReplacementDemo {
  static const originalRate = 'Fee Rate: 2.0 sat/vbyte';
  static const minimumReplacementMessage =
      'You need to increase the fee rate by at least 1 sat/vbyte compared to the original transaction';

  static const _weightPerVbyte = 250;
  static const _relayFloor = 25;
  static const _minimumReplacement = 750;

  bool _fastest = false;
  bool _invalidCustom = false;
  String _custom = '3';
  String? error;

  static int? _satPerKwu(String input) {
    final rate = double.tryParse(input.trim());
    final weightRate = rate == null ? null : rate * _weightPerVbyte;
    return weightRate != null && weightRate.isFinite
        ? weightRate.round()
        : null;
  }

  static String? preview(String input) {
    final rate = _satPerKwu(input);
    return rate == null ? null : '${rate / _weightPerVbyte} sat/vB';
  }

  static ({String message, bool belowFloor})? warning(String input) {
    final rate = _satPerKwu(input);
    if (rate == null) return null;
    if (rate < _relayFloor) {
      return (
        message: 'Fee rate must be at least 0.1 sat/vB.',
        belowFloor: true,
      );
    }
    if (rate >= _weightPerVbyte) return null;
    return (
      message: 'Sub-1 sat/vB transactions may take longer to confirm and may not propagate to all nodes.',
      belowFloor: false,
    );
  }

  void selectFastest() {
    _fastest = true;
    _invalidCustom = false;
    error = null;
  }

  void edit(String value) {
    _custom = value;
    final rate = _satPerKwu(value);
    _invalidCustom = rate == null || rate < _relayFloor;
    if (!_invalidCustom) {
      _fastest = false;
      error = null;
    }
  }

  void previewBroadcast() {
    final rate = _satPerKwu(_custom);
    if (_invalidCustom ||
        (!_fastest && (rate == null || rate < _minimumReplacement))) {
      error = minimumReplacementMessage;
    }
  }

  ReplaceByFeeOptionsData options(void Function(VoidCallback) update) => (
    fastestTitle: 'Fastest',
    fastestDescription: 'Estimated delivery ~ 10 minutes',
    fastestRate: 'Fee Rate: 8.5 sat/vbyte',
    fastestSelected: _fastest,
    onSelectFastest: () => update(selectFastest),
    customFee: (
      title: 'Custom fee',
      hint: 'Enter relative fee in sats/vB',
      suffix: 'sat/vB',
      initialValue: _custom,
      selected: !_fastest,
      focusNode: null,
      previewRateFor: preview,
      warningFor: warning,
      onChanged: (value) => update(() => edit(value)),
    ),
  );
}
