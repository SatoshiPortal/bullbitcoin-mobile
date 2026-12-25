import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/access_localizations.dart';

/// The app-unlock PIN screen as a pure page.
///
/// The owning feature keeps the unlock bloc: it builds the PIN field slot,
/// supplies attempt/cooldown state and the two enabled flags, and passes the
/// callbacks in. Nothing here reads the
/// unlock state, so the same widget renders in the app and in the dev atlas.
///
/// **Secrets.** The caller owns [pinField], including what it draws when
/// revealed. No PIN value is passed to this page.
class PinUnlockPage extends StatelessWidget {
  const PinUnlockPage({
    super.key,
    required this.pinField,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
    this.cooldownSeconds = 0,
    this.failedAttempts = 0,
    this.canPop = false,
    this.onBack,
    this.padEnabled = true,
    this.canSubmit = false,
  }) : assert(
         !canPop || onBack != null,
         'A page that can pop needs a back action to pop with',
       );

  /// The caller owns the PIN field, including what it draws when revealed.
  /// No PIN value is passed to this page.
  final Widget pinField;

  final int cooldownSeconds;
  final int failedAttempts;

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
  final VoidCallback onSubmit;

  // A cooldown means the last attempt was not verified, not incorrect.
  String? _attemptMessage(AccessLocalizations copy) {
    if (cooldownSeconds > 0) {
      return copy.appUnlockTryAgainIn(cooldownSeconds);
    }
    if (failedAttempts == 0) return null;
    return copy.appUnlockIncorrectPinError(
      failedAttempts,
      failedAttempts == 1
          ? copy.appUnlockAttemptSingular
          : copy.appUnlockAttemptPlural,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AccessLocalizations.of(context);
    final error = _attemptMessage(loc);
    final styles = context.bullType;
    final colors = context.bull;
    return PopScope(
      canPop: canPop,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          forceMaterialTransparency: true,
          automaticallyImplyLeading: false,
          flexibleSpace: BullTopBar(
            onBack: canPop ? onBack : null,
            title: loc.appUnlockScreenTitle,
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BullSpacing.page,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Gap(BullSpacing.xl),
                        Text(
                          loc.appUnlockEnterPinMessage,
                          textAlign: TextAlign.center,
                          style: styles.pageTitle.copyWith(
                            color: colors.onSurface,
                          ),
                          maxLines: 3,
                        ),
                        const Gap(BullSpacing.xl),
                        pinField,
                        const Gap(BullSpacing.sm),
                        if (error == null)
                          const SizedBox.shrink()
                        else
                          Text(
                            error,
                            textAlign: TextAlign.center,
                            style: styles.caption.copyWith(
                              color: colors.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                  vertical: BullSpacing.xs,
                ),
                child: BullButton.primary(
                  label: loc.appUnlockButton,
                  uppercase: true,
                  onPressed: canSubmit ? onSubmit : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
                child: BullPinPad(
                  scrambleHint: loc.pinCodeScrambleKeypadHint,
                  enabled: padEnabled,
                  onDigit: onDigit,
                  onBackspace: onBackspace,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
