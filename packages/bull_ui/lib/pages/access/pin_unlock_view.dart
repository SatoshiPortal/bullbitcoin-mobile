import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The app-unlock PIN screen as a pure page.
///
/// The owning feature keeps the unlock bloc: it resolves the digits typed so
/// far, the cooldown or incorrect-PIN sentence (already translated) and the
/// two enabled flags, and passes the callbacks in. Nothing here reads the
/// unlock state, so the same widget renders in the app and in the dev atlas.
///
/// **Secrets.** The typed [pin] only ever draws dots: `BullPinDots` excludes
/// them from the semantics tree, so a screen reader hears [prompt] and learns
/// the digits only from the keypad that was pressed. Do not add a semantic
/// label carrying [pin], and keep it out of logs and test output.
class PinUnlockView extends StatelessWidget {
  const PinUnlockView({
    super.key,
    required this.title,
    required this.prompt,
    required this.pin,
    required this.obscure,
    required this.showPinLabel,
    required this.hidePinLabel,
    required this.submitLabel,
    required this.scrambleHint,
    required this.onDigit,
    required this.onBackspace,
    required this.onToggleObscure,
    required this.onSubmit,
    this.errorMessage,
    this.canPop = false,
    this.onBack,
    this.padEnabled = true,
    this.canSubmit = false,
  }) : assert(
         !canPop || onBack != null,
         'A page that can pop needs a back action to pop with',
       );

  /// Top-bar title.
  final String title;

  /// The instruction above the dots; also the dots' accessible name.
  final String prompt;

  /// The digits typed so far, drawn as dots.
  final String pin;

  /// Whether the digits are hidden behind dots.
  final bool obscure;

  /// Accessible names of the show/hide eye.
  final String showPinLabel;
  final String hidePinLabel;

  /// Label of the submit button.
  final String submitLabel;

  /// Tooltip of the keypad's scramble key.
  final String scrambleHint;

  /// One line under the dots: an incorrect PIN or a cooldown countdown.
  ///
  /// Null when neither applies, which draws nothing and keeps the layout
  /// steady.
  final String? errorMessage;

  /// Whether the route may be popped; shows the top bar's back button.
  final bool canPop;
  final VoidCallback? onBack;

  /// False while a PIN is verified or a cooldown runs: the keypad greys out and
  /// ignores taps, so a queued digit cannot join the next attempt.
  final bool padEnabled;

  /// Whether the submit button accepts a tap.
  final bool canSubmit;

  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final error = errorMessage;
    final styles = context.bullType;
    final colors = context.bull;
    return PopScope(
      canPop: canPop,
      child: Scaffold(
        backgroundColor: colors.surface,
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          forceMaterialTransparency: true,
          automaticallyImplyLeading: false,
          flexibleSpace: BullTopBar(
            onBack: canPop ? onBack : null,
            title: title,
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Gap(30),
                        Text(
                          prompt,
                          textAlign: TextAlign.center,
                          style: styles.subtitle
                              .copyWith(fontWeight: FontWeight.w500)
                              .copyWith(color: colors.onSurface),
                          maxLines: 3,
                        ),
                        const Gap(30),
                        BullPinDots(
                          showLabel: showPinLabel,
                          hideLabel: hidePinLabel,
                          value: pin,
                          obscure: obscure,
                          semanticLabel: prompt,
                          onToggleObscure: onToggleObscure,
                        ),
                        const Gap(2),
                        if (error == null)
                          const SizedBox.shrink()
                        else
                          Text(
                            error,
                            textAlign: TextAlign.start,
                            style: styles.caption.copyWith(color: colors.error),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: BullPinPad(
                  scrambleHint: scrambleHint,
                  enabled: padEnabled,
                  onDigit: onDigit,
                  onBackspace: onBackspace,
                ),
              ),
              const Gap(32),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.viewInsetsOf(context).bottom + 10,
            ),
            child: BullButton.primary(
              label: submitLabel,
              textStyle: styles.subtitle.copyWith(fontWeight: FontWeight.w700),
              onPressed: canSubmit ? onSubmit : null,
            ),
          ),
        ),
      ),
    );
  }
}
