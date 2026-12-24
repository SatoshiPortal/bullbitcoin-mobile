import 'package:access/src/access_l10n.dart';
import 'package:access/src/presentation/bloc/pin_code_setting_bloc.dart';
import 'package:access_pages/access_pages.dart' show PinEntryPage, PinEntryStep;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

class ConfirmPinCodeView extends StatelessWidget {
  const ConfirmPinCodeView({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PinCodeSettingBloc>();
    final state = context.watch<PinCodeSettingBloc>().state;
    final loc = context.loc;

    void backHandler() => bloc.add(const PinCodeSettingStarted());

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        backHandler();
      },
      child: PinEntryPage(
        step: PinEntryStep.confirm,
        title: loc.pinCodeCreateButton,
        prompt: loc.pinCodeConfirmTitle,
        errorMessage: state.showConfirmationError
            ? loc.pinCodeMismatchError
            : null,
        submitLabel: loc.pinCodeConfirm,
        scrambleHint: loc.pinCodeScrambleKeypadHint,
        pinField: Builder(
          builder: (_) => BullPinDots(
            showLabel: loc.pinCodeShowPin,
            hideLabel: loc.pinCodeHidePin,
            value: state.pinCodeConfirmation,
            obscure: state.obscurePinCode,
            semanticLabel: loc.pinCodeConfirmTitle,
            onToggleObscure: () =>
                bloc.add(const PinCodeSettingPinCodeObscureToggled()),
          ),
        ),
        onBack: backHandler,
        onDigit: (digit) =>
            bloc.add(PinCodeSettingPinCodeConfirmationNumberAdded(digit)),
        onBackspace: () =>
            bloc.add(const PinCodeSettingPinCodeConfirmationNumberRemoved()),
        onSubmit: state.canConfirm
            ? () => bloc.add(const PinCodeSettingPinCodeConfirmed())
            : null,
      ),
    );
  }
}
