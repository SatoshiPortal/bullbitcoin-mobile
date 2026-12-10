import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

enum PinEntryStep { choose, confirm }

/// The two PIN entry steps share the same layout and keypad.
class PinEntryPage extends StatelessWidget {
  final PinEntryStep step;
  final String title;
  final String prompt;
  final String? description;
  final String? errorMessage;
  final String submitLabel;
  final String scrambleHint;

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
    required this.title,
    required this.prompt,
    this.description,
    this.errorMessage,
    required this.submitLabel,
    required this.scrambleHint,
    required this.pinField,
    required this.onBack,
    required this.onDigit,
    required this.onBackspace,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final description = this.description;
    final error = errorMessage;
    return Scaffold(
      backgroundColor: context.bull.surface,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(onBack: onBack, title: title),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      const Gap(30),
                      Semantics(
                        header: true,
                        child: Text(
                          prompt,
                          textAlign: .center,
                          style: context.bullType.subtitle
                              .copyWith(fontWeight: FontWeight.w500)
                              .copyWith(color: context.bull.onSurface),
                          maxLines: 3,
                        ),
                      ),
                      if (description != null) ...[
                        const Gap(16),
                        Text(
                          description,
                          textAlign: .center,
                          style: context.bullType.body.copyWith(
                            color: context.bull.onSurface,
                          ),
                        ),
                      ],
                      const Gap(30),
                      pinField,
                      if (step == PinEntryStep.confirm) ...[
                        const Gap(2),
                        if (error == null)
                          const SizedBox.shrink()
                        else
                          Text(
                            error,
                            textAlign: .start,
                            style: context.bullType.caption.copyWith(
                              color: context.bull.error,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: BullPinPad(
                scrambleHint: scrambleHint,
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
            bottom: MediaQuery.of(context).viewInsets.bottom + 10,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: BullButton.primary(
              label: submitLabel,
              textStyle: context.bullType.subtitle.copyWith(
                fontWeight: FontWeight.w700,
              ),
              onPressed: onSubmit,
            ),
          ),
        ),
      ),
    );
  }
}
