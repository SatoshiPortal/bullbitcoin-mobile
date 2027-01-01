import 'package:bull_ui/bull_ui.dart';
import 'package:fees_pages/fees_pages.dart' show CustomFeeInput;

/// Custom fee page (prototype `s-custom`): the fee is entered with
/// the number pad, which opens with the page. [onSubmit] applies the value
/// from the [useLabel] button, from Done on the iOS keyboard bar (the iOS
/// number pad has no check key) or from the keyboard check on Android. Null
/// leaves all three inert, and Done then only closes the keyboard. No
/// transaction state lives inside this view.
class CustomFeeEditor extends StatefulWidget {
  const CustomFeeEditor({
    super.key,
    required this.title,
    required this.switchLabel,
    required this.value,
    required this.unit,
    required this.help,
    required this.doneLabel,
    required this.useLabel,
    required this.onSwitchMode,
    required this.onChanged,
    required this.onBack,
    required this.onSubmit,
    this.focusNode,
    this.error,
    this.warning,
  });

  final String title;

  /// Names the unit the swap button switches to, e.g. "Total (sats)".
  final String switchLabel;
  final String value;
  final String unit;
  final String help;
  final String doneLabel;

  /// The button under the value that applies it (prototype "Use this fee").
  final String useLabel;
  final VoidCallback onSwitchMode;
  final ValueChanged<String> onChanged;
  final VoidCallback onBack;
  final ValueChanged<String>? onSubmit;
  final FocusNode? focusNode;
  final String? error;
  final String? warning;

  @override
  State<CustomFeeEditor> createState() => _CustomFeeEditorState();
}

class _CustomFeeEditorState extends State<CustomFeeEditor> {
  FocusNode? _ownFocus;

  FocusNode get _focus =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'custom fee'));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final submit = widget.onSubmit;
    final error = widget.error;
    return BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: BullKeyboardActions(
          doneText: widget.doneLabel,
          disableScroll: true,
          onDone: submit == null ? null : () => submit(widget.value),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullTopBar(title: widget.title, onBack: widget.onBack),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: BullSpacing.page,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Gap(BullSpacing.lg),
                      CustomFeeInput(
                        label: widget.title,
                        value: widget.value,
                        unit: widget.unit,
                        onChanged: widget.onChanged,
                        focusNode: _focus,
                        error: error,
                        onEditingComplete: submit == null ? () {} : null,
                        onDone: submit,
                      ),
                      if (error == null && widget.help.isNotEmpty)
                        Text(
                          widget.help,
                          textAlign: TextAlign.center,
                          style: context.bullType.body.copyWith(
                            color: context.bull.textMuted,
                          ),
                        ),
                      const Gap(BullSpacing.sm),
                      Center(
                        child: BullFlipButton(
                          label: widget.switchLabel,
                          onPressed: widget.onSwitchMode,
                        ),
                      ),
                      if (widget.warning case final message?) ...[
                        const Gap(BullSpacing.md),
                        BullNotice(body: message, tone: BullNoticeTone.warning),
                      ],
                      const Gap(BullSpacing.md),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.page,
                  BullSpacing.xs,
                  BullSpacing.page,
                  BullSpacing.xs,
                ),
                child: BullButton.primary(
                  label: widget.useLabel,
                  uppercase: true,
                  onPressed: submit == null ? null : () => submit(widget.value),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
