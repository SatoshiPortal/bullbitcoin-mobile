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
  final Widget? connectionTest;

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
    this.connectionTest,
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
      _input(username, label: username.hint),
      const Gap(8),
      _input(password, label: password.hint, obscure: true),
      const Gap(24),
      BullButton.primary(label: saveLabel, onPressed: onSave),
      const Gap(8),
      BullButton.secondary(label: resetLabel, onPressed: onReset),
      if (connectionTest case final test?) ...[const Gap(BullSpacing.sm), test],
    ],
  );

  Widget _input(
    SwapServerEditorField field, {
    required String label,
    bool obscure = false,
  }) => BullInputText(
    value: field.value,
    hint: field.hint,
    semanticLabel: label,
    autocorrect: false,
    enableSuggestions: false,
    obscure: obscure,
    onChanged: field.onChanged,
  );
}

class SwapServerTestContent extends StatelessWidget {
  final String label;
  final String host;
  final bool testing;
  final VoidCallback? onTest;
  final ({bool answered, String title, String detail})? outcome;

  const SwapServerTestContent({
    super.key,
    required this.label,
    required this.host,
    required this.testing,
    required this.onTest,
    required this.outcome,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullButton.secondary(label: label, onPressed: onTest),
      if (testing) ...[
        const Gap(16),
        BullAsyncStatus.progress(
          label: host,
          color: context.bull.textMuted,
          textStyle: context.bullType.label,
        ),
      ],
      if (outcome case final outcome?) ...[
        const Gap(16),
        _outcome(context, outcome.answered, outcome.title, outcome.detail),
      ],
    ],
  );

  Widget _outcome(
    BuildContext context,
    bool answered,
    String title,
    String detail,
  ) {
    final color = answered ? context.bull.success : context.bull.error;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: .start,
        children: [
          BullIcon(
            answered ? BullIcons.checkCircle : BullIcons.errorOutline,
            color: color,
            size: 24,
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                BullText(
                  title,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                  color: color,
                ),
                const Gap(2),
                BullText(
                  detail,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                  color: context.bull.text,
                ),
                const Gap(2),
                BullText(
                  host,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                  color: context.bull.textMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
