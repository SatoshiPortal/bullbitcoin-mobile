import 'package:access/src/access_l10n.dart';
import 'package:access/src/presentation/access_failure_l10n.dart';
import 'package:access/src/presentation/bloc/app_unlock_bloc.dart';
import 'package:access/src/locator.dart';
import 'package:access_pages/access_pages.dart' show PinUnlockPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';

/// The startup unlock route.
///
/// Keeps the unlock bloc and its side effects (snack bar, success callback,
/// cooldown tick) and renders the presentational [PinUnlockPage] from the
/// state it selects.
class PinCodeUnlockView extends StatelessWidget {
  const PinCodeUnlockView({
    super.key,
    required VoidCallback onSuccess,
    this.canPop = false,
    // Keep the public constructor parameter distinct from the private field.
    // ignore: prefer_initializing_formals
  }) : _onSuccess = onSuccess;

  final VoidCallback _onSuccess;
  final bool canPop;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          accessLocator<AppUnlockBloc>()..add(const AppUnlockStarted()),
      child: BlocListener<AppUnlockBloc, AppUnlockState>(
        listenWhen: (previous, current) =>
            previous.timeoutSeconds != current.timeoutSeconds ||
            previous.status != current.status,
        listener: (context, state) async {
          if (state.status == AppUnlockStatus.failure) {
            if (state.failure case final failure?) {
              BullSnackBar.show(
                context,
                message: failure.toTranslated(context),
              );
            }
          } else if (state.status == AppUnlockStatus.success) {
            _onSuccess();
          } else if (state.timeoutSeconds > 0) {
            await Future.delayed(const Duration(seconds: 1), () {
              if (context.mounted) {
                context.read<AppUnlockBloc>().add(
                  const AppUnlockCountdownTick(),
                );
              }
            });
          }
        },
        child: PinCodeUnlockInputView(canPop: canPop),
      ),
    );
  }
}

/// Builds [PinUnlockPage] from the unlock bloc.
///
/// One selector keeps the page in step with a single state read: every prop it
/// derives changes together on input, verification and cooldown ticks.
class PinCodeUnlockInputView extends StatelessWidget {
  const PinCodeUnlockInputView({super.key, this.canPop = false});

  final bool canPop;

  @override
  Widget build(BuildContext context) {
    return BlocSelector<AppUnlockBloc, AppUnlockState, _UnlockViewProps>(
      selector: (state) => (
        pin: state.pinCode,
        obscure: state.obscurePinCode,
        status: state.status,
        isVerifying: state.isVerifying,
        showError: state.showError,
        failedAttempts: state.failedAttempts,
        timeoutSeconds: state.timeoutSeconds,
        canSubmit: state.canSubmit,
      ),
      builder: (context, props) => PinUnlockPage(
        title: context.loc.appUnlockScreenTitle,
        prompt: context.loc.appUnlockEnterPinMessage,
        pinField: BullPinDots(
          showLabel: context.loc.pinCodeShowPin,
          hideLabel: context.loc.pinCodeHidePin,
          value: props.pin,
          obscure: props.obscure,
          semanticLabel: context.loc.appUnlockEnterPinMessage,
          onToggleObscure: () => context.read<AppUnlockBloc>().add(
            AppUnlockPinCodeObscureToggled(),
          ),
        ),
        submitLabel: context.loc.appUnlockButton,
        scrambleHint: context.loc.pinCodeScrambleKeypadHint,
        errorMessage: _errorMessage(context, props),
        canPop: canPop,
        onBack: canPop ? () => context.pop() : null,
        padEnabled:
            props.status != AppUnlockStatus.success &&
            props.timeoutSeconds == 0 &&
            !props.isVerifying,
        canSubmit: props.canSubmit,
        onDigit: (digit) => context.read<AppUnlockBloc>().add(
          AppUnlockPinCodeNumberAdded(digit),
        ),
        onBackspace: () => context.read<AppUnlockBloc>().add(
          const AppUnlockPinCodeNumberRemoved(),
        ),
        onSubmit: () =>
            context.read<AppUnlockBloc>().add(const AppUnlockSubmitted()),
      ),
    );
  }

  /// The cooldown line replaces the incorrect-PIN one: the last attempt was
  /// never verified, so calling it incorrect would leak nothing but confuse the
  /// user.
  String? _errorMessage(BuildContext context, _UnlockViewProps props) {
    if (props.timeoutSeconds > 0) {
      return context.loc.appUnlockTryAgainIn(props.timeoutSeconds);
    }
    if (!props.showError || props.failedAttempts == 0) return null;
    return context.loc.appUnlockIncorrectPinError(
      props.failedAttempts,
      props.failedAttempts == 1
          ? context.loc.appUnlockAttemptSingular
          : context.loc.appUnlockAttemptPlural,
    );
  }
}

typedef _UnlockViewProps = ({
  String pin,
  bool obscure,
  AppUnlockStatus status,
  bool isVerifying,
  bool showError,
  int failedAttempts,
  int timeoutSeconds,
  bool canSubmit,
});
