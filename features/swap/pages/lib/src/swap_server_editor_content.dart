import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

import '../generated/l10n/swap_localizations.dart';

typedef SwapServerEditorField = ({
  String value,
  ValueChanged<String> onChanged,
});

enum SwapServerTestOutcome { answered, refused, unreachable }

class SwapServerEditorContent extends StatelessWidget {
  final String defaultHost;
  final SwapServerEditorField address;
  final bool invalidAddress;
  final SwapServerEditorField? username;
  final SwapServerEditorField? password;
  final VoidCallback? onSave;
  final VoidCallback? onReset;
  final Widget? connectionTest;

  const SwapServerEditorContent({
    super.key,
    required this.defaultHost,
    required this.address,
    required this.invalidAddress,
    required this.username,
    required this.password,
    required this.onSave,
    required this.onReset,
    this.connectionTest,
  });

  static Future<void> show(BuildContext context, WidgetBuilder builder) =>
      BullDialog.show<void>(
        context: context,
        builder: builder,
        useRootNavigator: false,
      );

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          header: true,
          namesRoute: true,
          label: copy.swapServerTitle,
          child: BullText(
            copy.swapServerSubtitle,
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            color: context.bull.textMuted,
          ),
        ),
        const Gap(16),
        _input(address, hint: defaultHost, label: copy.swapServerTitle),
        if (invalidAddress) ...[
          const Gap(8),
          BullText(
            copy.swapServerInvalid,
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            color: context.bull.error,
          ),
        ],
        if ((username, password) case (final username?, final password?)) ...[
          const Gap(16),
          BullText(
            copy.swapServerBasicAuthSubtitle,
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            color: context.bull.textMuted,
          ),
          const Gap(8),
          _input(username, label: copy.swapServerBasicAuthUsernameHint),
          const Gap(8),
          _ServerPasswordField(
            field: password,
            label: copy.swapServerBasicAuthPasswordHint,
          ),
        ],
        const Gap(24),
        BullButton.primary(label: copy.save, onPressed: onSave),
        const Gap(8),
        BullButton.secondary(label: copy.swapServerReset, onPressed: onReset),
        if (connectionTest case final test?) ...[
          const Gap(BullSpacing.sm),
          test,
        ],
      ],
    );
  }

  Widget _input(
    SwapServerEditorField field, {
    String? hint,
    required String label,
  }) => BullInputText(
    value: field.value,
    hint: hint,
    label: label,
    autocorrect: false,
    enableSuggestions: false,
    onChanged: field.onChanged,
  );
}

final class _ServerPasswordField extends StatefulWidget {
  final SwapServerEditorField field;
  final String label;

  const _ServerPasswordField({required this.field, required this.label});

  @override
  State<_ServerPasswordField> createState() => _ServerPasswordFieldState();
}

final class _ServerPasswordFieldState extends State<_ServerPasswordField> {
  late final _controller = TextEditingController(text: widget.field.value);

  @override
  void didUpdateWidget(_ServerPasswordField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final value = widget.field.value;
    if (value != oldWidget.field.value && value != _controller.text) {
      _controller.text = value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BullTextFormField(
    labelText: widget.label,
    controller: _controller,
    obscureText: true,
    protectValue: true,
    onChanged: widget.field.onChanged,
  );
}

class SwapServerTestContent extends StatelessWidget {
  final String host;
  final bool testing;
  final VoidCallback? onTest;
  final SwapServerTestOutcome? outcome;

  const SwapServerTestContent({
    super.key,
    required this.host,
    required this.testing,
    required this.onTest,
    required this.outcome,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    final outcomeCopy = switch (outcome) {
      null => null,
      SwapServerTestOutcome.answered => (
        true,
        copy.swapServerTestOkTitle,
        copy.swapServerTestOk,
      ),
      SwapServerTestOutcome.refused => (
        false,
        copy.swapServerTestRejectedTitle,
        copy.swapServerTestRejected,
      ),
      SwapServerTestOutcome.unreachable => (
        false,
        copy.swapServerTestUnreachableTitle,
        copy.swapServerTestUnreachable,
      ),
    };
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        BullButton.secondary(
          label: testing ? copy.swapServerTesting : copy.swapServerTest,
          onPressed: onTest,
        ),
        if (testing) ...[
          const Gap(16),
          BullAsyncStatus.progress(
            label: host,
            color: context.bull.textMuted,
            textStyle: context.bullType.label,
          ),
        ],
        if (outcomeCopy case (final answered, final title, final detail)) ...[
          const Gap(16),
          _outcome(context, answered, title, detail),
        ],
      ],
    );
  }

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
