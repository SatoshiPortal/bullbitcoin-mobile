import 'package:access/src/access_l10n.dart';
import 'package:access/src/presentation/bloc/pin_code_setting_bloc.dart';
import 'package:access_pages/access_pages.dart' show PinEntryPage, PinEntryStep;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class ChoosePinCodeView extends StatelessWidget {
  const ChoosePinCodeView({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PinCodeSettingBloc>();
    final state = context.watch<PinCodeSettingBloc>().state;
    final loc = context.loc;

    return PinEntryPage(
      step: PinEntryStep.choose,
      title: loc.pinCodeCreateButton,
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
