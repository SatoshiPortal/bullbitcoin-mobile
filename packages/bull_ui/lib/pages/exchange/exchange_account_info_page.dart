import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show AlignmentDirectional;

/// One account row. A [tone] shows the value as a status pill; an [onCopy]
/// adds a copy action whose icon briefly turns into a check.
typedef ExchangeAccountField = ({
  String label,
  String value,
  BullStatusTone? tone,
  VoidCallback? onCopy,
});

class ExchangeAccountInfoPage extends StatelessWidget {
  final String title;
  final List<ExchangeAccountField> fields;
  final bool loading;
  final String? error;
  final String retryLabel;
  final String copyLabel;
  final VoidCallback? onRetry;
  final VoidCallback onBack;

  const ExchangeAccountInfoPage({
    required this.title,
    required this.fields,
    this.loading = false,
    this.error,
    required this.retryLabel,
    required this.copyLabel,
    this.onRetry,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    progress: BullFadingLinearProgress(
      trigger: loading,
      backgroundColor: context.bull.surface,
      foregroundColor: context.bull.primary,
    ),
    body: _content(context),
  );

  Widget _content(BuildContext context) {
    if (fields.isEmpty) {
      if (loading) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.lg),
          if (error case final message?)
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(
                  color: context.bull.error,
                ),
              ),
            ),
          if (onRetry case final retry?) ...[
            const Gap(BullSpacing.md),
            BullButton.secondary(label: retryLabel, onPressed: retry),
          ],
        ],
      );
    }
    return BullDetailsTable(
      framed: false,
      items: [
        for (final field in fields)
          BullDetailsTableItem(
            label: field.label,
            displayValue: field.tone == null && field.onCopy == null
                ? field.value
                : null,
            displayWidget: switch ((field.tone, field.onCopy)) {
              (final tone?, _) => Align(
                alignment: AlignmentDirectional.centerEnd,
                child: BullBadge(
                  label: field.value,
                  uppercase: true,
                  background: tone.textColor(context).withValues(alpha: 0.12),
                  foreground: tone.textColor(context),
                ),
              ),
              (null, final copy?) => Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      field.value,
                      textAlign: TextAlign.end,
                      style: context.bullType.body,
                    ),
                  ),
                  BullCopyAction(label: copyLabel, onCopy: copy),
                ],
              ),
              (null, null) => null,
            },
          ),
      ],
    );
  }
}
