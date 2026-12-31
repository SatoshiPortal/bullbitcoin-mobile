import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/bull_typography.dart';
import 'bull_input_action.dart';
import 'input_frame.dart';

/// A labelled field for a secret the user has to type on the system keyboard,
/// such as a BIP39 passphrase.
///
/// Hardened by construction, with no option to loosen it:
/// - requests no IME suggestions, autocorrect, personalised learning, autofill or smart punctuation (iOS turning `'` into `’` would derive another wallet); the keyboard still receives the typed text;
/// - the text is obscured until the user reveals it with the trailing toggle;
/// - no selection, so nothing can be copied out of the field;
/// - the Flutter semantics tree exposes the [label], [hint] and toggle without the value or its length. Native iOS VoiceOver behaviour while the value is revealed still requires device verification.
///
/// The value is reported through [onChanged] only; the field never exposes it.
class BullSecretTextInput extends StatefulWidget {
  const BullSecretTextInput({
    super.key,
    required this.label,
    required this.onChanged,
    required this.showLabel,
    required this.hideLabel,
    this.hint = '',
  });

  /// Label shown inside the field, and the field's only accessible name.
  final String label;

  /// Fired on every change.
  final ValueChanged<String> onChanged;

  /// Accessible name of the toggle while the value is hidden.
  final String showLabel;

  /// Accessible name of the toggle while the value is shown.
  final String hideLabel;

  /// Placeholder text.
  final String hint;

  @override
  State<BullSecretTextInput> createState() => _BullSecretTextInputState();
}

class _BullSecretTextInputState extends State<BullSecretTextInput> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _obscured = true;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// iOS maps `visiblePassword` to an ASCII-only keyboard, which would make a
  /// non-ASCII passphrase untypeable. Android keeps every keyboard, and the
  /// variation tells the IME the value is a password.
  TextInputType get _keyboardType => defaultTargetPlatform == .iOS
      ? TextInputType.text
      : TextInputType.visiblePassword;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return ListenableBuilder(
      listenable: _focusNode,
      builder: (context, _) => InputFrame(
        label: widget.label,
        focused: _focusNode.hasFocus,
        action: BullInputAction(
          tooltip: _obscured ? widget.showLabel : widget.hideLabel,
          onPressed: () => setState(() => _obscured = !_obscured),
          icon: _obscured ? Icons.visibility_outlined : Icons.visibility_off,
        ),
        // A TextField publishes its text (or one dot per character) as
        // its semantics value. The replacement node keeps the field
        // findable and focusable by name, and carries nothing else.
        child: Semantics(
          label: widget.label,
          hint: widget.hint,
          textField: true,
          // Keep the native node marked as a password even when revealed.
          obscured: true,
          focusable: true,
          focused: _focusNode.hasFocus,
          onTap: _focusNode.requestFocus,
          excludeSemantics: true,
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            onChanged: widget.onChanged,
            obscureText: _obscured,
            keyboardType: _keyboardType,
            textInputAction: TextInputAction.done,
            maxLines: 1,
            enableSuggestions: false,
            autocorrect: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            enableInteractiveSelection: false,
            contextMenuBuilder: (_, _) => const SizedBox.shrink(),
            style: context.bullType.body.copyWith(color: colors.text),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: context.bullType.body.copyWith(
                color: colors.textMuted,
              ),
              isCollapsed: true,
              filled: false,
              border: InputBorder.none,
            ),
          ),
        ),
      ),
    );
  }
}
