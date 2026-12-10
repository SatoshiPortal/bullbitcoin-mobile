import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpHeaderValidationPage extends StatelessWidget {
  final String title;
  final String status;
  final String? description;
  final String? invalidChainDetail;
  final bool failed;
  final double? progress;
  final String progressLabel;
  final String percentLabel;
  final VoidCallback? onBack;

  const SpHeaderValidationPage({
    super.key,
    required this.title,
    required this.status,
    required this.failed,
    required this.progress,
    required this.progressLabel,
    required this.percentLabel,
    this.description,
    this.invalidChainDetail,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final muted = context.bull.textMuted;
    final error = context.bull.error;
    final label = context.bullType.label.copyWith(fontWeight: FontWeight.w400);
    final progressStyle = label.copyWith(color: failed ? error : muted);
    return Scaffold(
      appBar: AppBar(
        leading: onBack == null ? null : BackButton(onPressed: onBack),
        title: Text(
          title,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: failed
                  ? context.bull.errorContainer
                  : context.bull.surface,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  status,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (description case final text?) ...[
                  const Gap(8),
                  Text(text, style: label.copyWith(color: muted)),
                ],
                if (invalidChainDetail case final text?) ...[
                  const Gap(8),
                  Text(text, style: label.copyWith(color: error)),
                ],
                if (progress case final value?) ...[
                  const Gap(12),
                  LinearProgressIndicator(
                    value: value,
                    backgroundColor: context.bull.surfaceContainerHighest,
                    color: failed ? error : context.bull.success,
                  ),
                  const Gap(8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(progressLabel, style: progressStyle),
                      ),
                      Text(percentLabel, style: progressStyle),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
