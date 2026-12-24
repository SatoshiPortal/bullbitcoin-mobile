import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/access_localizations.dart';

enum PinEntryStep { choose, confirm }

/// The two PIN entry steps share the same layout and keypad.
class PinEntryPage extends StatelessWidget {
  final PinEntryStep step;
  final bool showMismatch;

  /// The caller owns the PIN field, including what it draws when revealed.
  /// No PIN value is passed to this page.
  final Widget pinField;
  final VoidCallback onBack;
  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback? onSubmit;

  const PinEntryPage({
    super.key,
    required this.step,
    this.showMismatch = false,
    required this.pinField,
    required this.onBack,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final loc = AccessLocalizations.of(context);
    final choosing = step == PinEntryStep.choose;
    final prompt = choosing ? null : loc.pinCodeConfirmTitle;
    final description = choosing ? loc.pinCodeCreateDescription : null;
    final submitLabel = choosing ? loc.pinCodeContinue : loc.pinCodeConfirm;
    final error = showMismatch ? loc.pinCodeMismatchError : null;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          onBack: onBack,
          title: loc.pinCodeCreateButton,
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
                    crossAxisAlignment: .stretch,
                    children: [
                      const Gap(BullSpacing.xl),
                      if (prompt != null) ...[
                        Semantics(
                          header: true,
                          child: Text(
                            prompt,
                            textAlign: .center,
                            style: context.bullType.pageTitle.copyWith(
                              color: context.bull.onSurface,
                            ),
                            maxLines: 3,
                          ),
                        ),
                        if (description != null) const Gap(BullSpacing.xs),
                      ],
                      if (description != null)
                        Text(
                          description,
                          textAlign: .center,
                          style: context.bullType.body.copyWith(
                            color: context.bull.textMuted,
                          ),
                        ),
                      const Gap(BullSpacing.xl),
                      pinField,
                      if (step == PinEntryStep.confirm) ...[
                        const Gap(BullSpacing.sm),
                        if (error == null)
                          const SizedBox.shrink()
                        else
                          Text(
                            error,
                            textAlign: .center,
                            style: context.bullType.caption.copyWith(
                              color: context.bull.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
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
                label: submitLabel,
                uppercase: true,
                onPressed: onSubmit,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
              child: BullPinPad(
                scrambleHint: loc.pinCodeScrambleKeypadHint,
                onDigit: onDigit,
                onBackspace: onBackspace,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
