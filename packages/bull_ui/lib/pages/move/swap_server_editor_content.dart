import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

typedef SwapServerEditorField = ({
  String value,
  String hint,
  ValueChanged<String> onChanged,
});

class SwapServerEditorContent extends StatelessWidget {
  final String title;
  final String subtitle;
  final SwapServerEditorField address;
  final String? error;
  final String authSubtitle;
  final SwapServerEditorField username;
  final SwapServerEditorField password;
  final String saveLabel;
  final VoidCallback? onSave;
  final String resetLabel;
  final VoidCallback? onReset;
  final Widget? test;

  const SwapServerEditorContent({
    super.key,
    required this.title,
    required this.subtitle,
    required this.address,
    required this.error,
    required this.authSubtitle,
    required this.username,
    required this.password,
    required this.saveLabel,
    required this.onSave,
    required this.resetLabel,
    required this.onReset,
    this.test,
  });

  static Future<void> show(BuildContext context, WidgetBuilder builder) =>
      BullDialog.show<void>(context: context, builder: builder);

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: .stretch,
    children: [
      Semantics(
        header: true,
        namesRoute: true,
        child: BullText(
          title,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          color: context.bull.text,
        ),
      ),
      const Gap(8),
      BullText(
        subtitle,
        style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
        color: context.bull.textMuted,
      ),
      const Gap(16),
      _input(address, label: title),
      if (error case final message?) ...[
        const Gap(8),
        BullText(
          message,
          style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
          color: context.bull.error,
        ),
      ],
      const Gap(16),
      BullText(
        authSubtitle,
        style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
        color: context.bull.textMuted,
      ),
      const Gap(8),
      _input(username, named: true),
      const Gap(8),
      _input(password, named: true, obscure: true),
      const Gap(24),
      BullButton.primary(label: saveLabel, onPressed: onSave),
      const Gap(8),
      BullButton.secondary(label: resetLabel, onPressed: onReset),
      if (test case final content?) ...[const Gap(BullSpacing.sm), content],
    ],
  );

  Widget _input(
    SwapServerEditorField field, {
    bool named = false,
    bool obscure = false,
    String? label,
  }) => BullInputText(
    value: field.value,
    hint: field.hint,
    semanticLabel: label ?? (named ? field.hint : null),
    autocorrect: false,
    enableSuggestions: false,
    obscure: obscure,
    onChanged: field.onChanged,
  );
}
