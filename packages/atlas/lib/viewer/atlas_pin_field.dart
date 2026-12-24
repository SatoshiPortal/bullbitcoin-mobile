import 'package:access_pages/access_pages.dart'
    show AccessLocalizations, PinEntryStep;
import 'package:bull_ui/bull_ui.dart' show BullPinDots;
import 'package:material_ui/material_ui.dart';

/// A preview only: the filled state uses synthetic digits and accepts no PIN.
class AtlasPinField extends StatelessWidget {
  const AtlasPinField({
    super.key,
    this.step,
    this.filled = false,
    this.obscure = true,
    required this.onToggleObscure,
  });

  final PinEntryStep? step;
  final bool filled;
  final bool obscure;
  final VoidCallback onToggleObscure;

  @override
  Widget build(BuildContext context) {
    final loc = AccessLocalizations.of(context);
    return BullPinDots(
      value: filled ? '0000' : '',
      obscure: obscure,
      showLabel: loc.pinCodeShowPin,
      hideLabel: loc.pinCodeHidePin,
      semanticLabel: switch (step) {
        .choose => loc.pinCodeCreateTitle,
        .confirm => loc.pinCodeConfirmTitle,
        null => loc.appUnlockEnterPinMessage,
      },
      hint: step == .choose ? loc.pinCodeLengthHint(4, 8) : null,
      onToggleObscure: onToggleObscure,
    );
  }
}
