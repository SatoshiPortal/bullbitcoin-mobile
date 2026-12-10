import 'package:access/src/access_l10n.dart';
import 'package:access/src/presentation/bloc/pin_code_setting_bloc.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ChoosePinCodeScreen extends StatelessWidget {
  const ChoosePinCodeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PinCodeSettingBloc>();
    final state = context.watch<PinCodeSettingBloc>().state;
    final loc = context.loc;

    return PinEntryView(
      step: PinEntryStep.choose,
      title: loc.pinCodeAuthentication,
      prompt: loc.pinCodeCreateTitle,
      description: loc.pinCodeCreateDescription,
      submitLabel: loc.pinCodeContinue,
      scrambleHint: loc.pinCodeScrambleKeypadHint,
      pinField: Builder(
        builder: (_) => BullPinDots(
          showLabel: loc.pinCodeShowPin,
          hint: loc.pinCodeLengthHint(
            state.minPinCodeLength,
            state.maxPinCodeLength,
          ),
          hideLabel: loc.pinCodeHidePin,
          value: state.pinCode,
          obscure: state.obscurePinCode,
          semanticLabel: loc.pinCodeCreateTitle,
          onToggleObscure: () =>
              bloc.add(const PinCodeSettingPinCodeObscureToggled()),
        ),
      ),
      onBack: () => context.pop(),
      onDigit: (digit) => bloc.add(PinCodeSettingPinCodeNumberAdded(digit)),
      onBackspace: () => bloc.add(const PinCodeSettingPinCodeNumberRemoved()),
      onSubmit: state.isValidPinCode
          ? () => bloc.add(const PinCodeSettingPinCodeChosen())
          : null,
    );
  }
}
