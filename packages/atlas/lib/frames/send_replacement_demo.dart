import 'package:bull_ui/pages.dart' show ReplaceByFeeOptionsData;
import 'package:material_ui/material_ui.dart' show VoidCallback;

typedef _CustomFeeExample = ({
  String preview,
  ({String message, bool belowFloor})? warning,
  String? rejection,
});

/// An offline replacement example with fixed fees and no broadcast service.
final class SendReplacementDemo {
  static const originalRate = 'Fee Rate: 2.0 sat/vbyte';
  static const minimumReplacementMessage =
      'You need to increase the fee rate by at least 1 sat/vbyte compared to the original transaction';
  static const unsupportedExample =
      'Try a demo fee: 0.05, 0.5, 2.5 or 3.00 sat/vB.';

  static const _initialExample = '3.00';

  // Literal inputs and their screen states, not a fee validator. Even a
  // nearby value is unsupported unless it has its own example.
  static const _examples = <String, _CustomFeeExample>{
    '0.05': (
      preview: '0.05 sat/vB',
      warning: (
        message: 'Fee rate must be at least 0.1 sat/vB.',
        belowFloor: true,
      ),
      rejection: minimumReplacementMessage,
    ),
    '0.5': (
      preview: '0.5 sat/vB',
      warning: (
        message: 'Sub-1 sat/vB transactions may take longer to confirm and may not propagate to all nodes.',
        belowFloor: false,
      ),
      rejection: minimumReplacementMessage,
    ),
    '2.5': (
      preview: '2.5 sat/vB',
      warning: null,
      rejection: minimumReplacementMessage,
    ),
    _initialExample: (preview: '3.0 sat/vB', warning: null, rejection: null),
  };

  bool _fastest = false;
  String _custom = _initialExample;
  String? error;

  static String? preview(String input) => _examples[input.trim()]?.preview;

  static ({String message, bool belowFloor})? warning(String input) =>
      _examples[input.trim()]?.warning;

  void selectFastest() {
    _fastest = true;
    error = null;
  }

  void edit(String value) {
    _custom = value;
    _fastest = false;
    error = null;
  }

  void previewBroadcast() {
    final example = _examples[_custom.trim()];
    error = _fastest
        ? null
        : example == null
        ? unsupportedExample
        : example.rejection;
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
