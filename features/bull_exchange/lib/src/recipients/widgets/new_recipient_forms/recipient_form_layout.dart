import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart';

/// Shared scrollable form body with a bottom-pinned continue action for new
/// recipient forms.
final class RecipientFormLayout extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final AutovalidateMode autovalidateMode;
  final List<Widget> header;
  final List<Widget> fields;
  final Widget footer;

  const RecipientFormLayout({
    super.key,
    required this.formKey,
    this.autovalidateMode = AutovalidateMode.disabled,
    this.header = const [],
    required this.fields,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return BullPinnedActions(
      actions: footer,
      applyHorizontalPadding: false,
      child: SingleChildScrollView(
        child: Form(
          key: formKey,
          autovalidateMode: autovalidateMode,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [...header, ...fields, const Gap(BullSpacing.md)],
          ),
        ),
      ),
    );
  }
}
