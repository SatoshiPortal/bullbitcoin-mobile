import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpSetupNetwork extends StatelessWidget {
  final String label;
  final String network;

  const SpSetupNetwork({super.key, required this.label, required this.network});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: context.bullType.body),
      const Gap(4),
      Text(network),
    ],
  );
}

class SpSetupPage extends StatelessWidget {
  final String title;
  final bool isBusy;
  final Widget form;

  const SpSetupPage({
    super.key,
    required this.title,
    required this.isBusy,
    required this.form,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: Column(
      children: [
        if (isBusy)
          LinearProgressIndicator(
            backgroundColor: context.bull.surface,
            color: context.bull.primary,
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: form,
          ),
        ),
      ],
    ),
  );
}

class SpScanStartOptions extends StatelessWidget {
  final String label;
  final List<({String title, String subtitle})> options;
  final int selected;
  final ValueChanged<int>? onChanged;

  const SpScanStartOptions({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: context.bullType.body),
      const Gap(4),
      RadioGroup<int>(
        groupValue: selected,
        onChanged: (value) {
          if (value != null) onChanged?.call(value);
        },
        child: Column(
          children: [
            for (final (index, option) in options.indexed) ...[
              RadioListTile<int>(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                  side: BorderSide(color: context.bull.onSecondaryFixed),
                ),
                title: Text(
                  option.title,
                  style: context.bullType.subtitle.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                ),
                subtitle: Text(
                  option.subtitle,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                ),
                value: index,
              ),
              const Gap(16),
            ],
          ],
        ),
      ),
    ],
  );
}
