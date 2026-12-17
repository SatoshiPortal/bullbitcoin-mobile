import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpBackendSubmit extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const SpBackendSubmit({
    super.key,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) =>
      BullButton.primary(label: label, onPressed: onPressed);
}

enum SpBackendTestDisplay { untested, testing, connected, failed }

typedef SpBackendFieldData = ({
  String label,
  String value,
  SpBackendTestDisplay status,
  String statusLabel,
  ValueChanged<String> onChanged,
  VoidCallback onTest,
});

class SpBackendFormSection extends StatefulWidget {
  final Widget networkField;
  final Widget? extraFields;
  final SpBackendFieldData blindbit;
  final SpBackendFieldData electrum;
  final String testLabel;
  final String? fetchDefaultsLabel;
  final VoidCallback? onFetchDefaults;
  final bool isBusy;
  final Widget submit;
  final String? error;

  const SpBackendFormSection({
    super.key,
    required this.networkField,
    required this.blindbit,
    required this.electrum,
    required this.testLabel,
    required this.isBusy,
    required this.submit,
    this.extraFields,
    this.fetchDefaultsLabel,
    this.onFetchDefaults,
    this.error,
  });

  @override
  State<SpBackendFormSection> createState() => _SpBackendFormSectionState();
}

class _SpBackendFormSectionState extends State<SpBackendFormSection> {
  late final TextEditingController _blindbit;
  late final TextEditingController _electrum;

  @override
  void initState() {
    super.initState();
    _blindbit = TextEditingController(text: widget.blindbit.value);
    _electrum = TextEditingController(text: widget.electrum.value);
  }

  @override
  void didUpdateWidget(covariant SpBackendFormSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_blindbit.text != widget.blindbit.value) {
      _blindbit.text = widget.blindbit.value;
    }
    if (_electrum.text != widget.electrum.value) {
      _electrum.text = widget.electrum.value;
    }
  }

  @override
  void dispose() {
    _blindbit.dispose();
    _electrum.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      widget.networkField,
      const Gap(16),
      if (widget.fetchDefaultsLabel case final label?) ...[
        BullButton.secondary(onPressed: widget.onFetchDefaults, label: label),
        const Gap(16),
      ],
      _urlField(context, widget.blindbit, _blindbit),
      const Gap(12),
      _urlField(context, widget.electrum, _electrum),
      if (widget.extraFields case final fields?) ...[const Gap(16), fields],
      const Gap(24),
      widget.submit,
      if (widget.error case final error?) ...[
        const Gap(16),
        Text(
          error,
          style: context.bullType.body.copyWith(color: context.bull.error),
        ),
      ],
    ],
  );

  Widget _urlField(
    BuildContext context,
    SpBackendFieldData field,
    TextEditingController controller,
  ) {
    final editable =
        !widget.isBusy && field.status != SpBackendTestDisplay.testing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: BullLabeledTextInput(
                label: field.label,
                controller: controller,
                value: controller.text,
                maxLines: 1,
                onChanged: editable ? field.onChanged : null,
              ),
            ),
            const Gap(8),
            BullButton.secondary(
              size: BullButtonSize.small,
              compact: true,
              label: widget.testLabel,
              onPressed: !editable || controller.text.isEmpty
                  ? null
                  : field.onTest,
              textStyle: context.bullType.caption,
            ),
          ],
        ),
        _status(context, field),
      ],
    );
  }

  Widget _status(BuildContext context, SpBackendFieldData field) {
    if (field.status == SpBackendTestDisplay.untested) {
      return const SizedBox(height: 4);
    }
    final color = switch (field.status) {
      SpBackendTestDisplay.connected => context.bull.success,
      SpBackendTestDisplay.failed => context.bull.error,
      _ => context.bull.outline,
    };
    final label = Text(
      field.statusLabel,
      style: context.bullType.label.copyWith(
        fontWeight: FontWeight.w400,
        color: color,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: field.status == SpBackendTestDisplay.connected
          ? Row(
              children: [
                Icon(Icons.check_circle, size: 14, color: color),
                const Gap(4),
                label,
              ],
            )
          : label,
    );
  }
}
