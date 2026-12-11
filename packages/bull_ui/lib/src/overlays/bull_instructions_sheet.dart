import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:bull_ui/src/data_display/bull_text.dart';
import 'package:bull_ui/src/overlays/bull_bottom_sheet.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/src/layout/gap.dart';

/// A bottom sheet that lists numbered instruction steps.
///
/// Shows a centered [title], an optional [subtitle] and a scrollable list of
/// auto-numbered [instructions]. Use [BullInstructionsSheet.show] to present it
/// through [BullBottomSheet].
class BullInstructionsSheet extends StatelessWidget {
  const BullInstructionsSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.instructions,
    this.onClose,
    this.closeTooltip,
  });

  /// Sheet header title.
  final String title;

  /// Optional descriptive subtitle under the title.
  final String? subtitle;

  /// The instruction lines, rendered as a numbered list.
  final List<String> instructions;

  /// Invoked by the close icon; defaults to popping the sheet.
  final VoidCallback? onClose;

  /// Use a labeled 48 dp close control when supplied by the caller.
  final String? closeTooltip;

  /// Present the instructions sheet via [BullBottomSheet].
  static Future<void> show(
    BuildContext context, {
    required String title,
    String? subtitle,
    required List<String> instructions,
    VoidCallback? onClose,
    String? closeTooltip,
  }) {
    return BullBottomSheet.show(
      context: context,
      child: BullInstructionsSheet(
        title: title,
        subtitle: subtitle,
        instructions: instructions,
        onClose: onClose,
        closeTooltip: closeTooltip,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final closeTooltip = this.closeTooltip;
    final close = onClose ?? () => Navigator.of(context).pop();
    final subtitle = this.subtitle;
    final heading = BullText(
      title,
      style: context.bullType.subtitle.copyWith(fontWeight: FontWeight.w500),
      textAlign: TextAlign.center,
    );
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            child: Column(
              children: [
                const Gap(20),
                // Title row with close button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Gap(closeTooltip == null ? 24 : 48),
                    Expanded(
                      child: closeTooltip == null
                          ? heading
                          : Semantics(
                              header: true,
                              namesRoute: true,
                              child: heading,
                            ),
                    ),
                    if (closeTooltip == null)
                      GestureDetector(
                        onTap: close,
                        child: const Icon(Icons.close),
                      )
                    else
                      IconButton(
                        tooltip: closeTooltip,
                        onPressed: close,
                        icon: const Icon(Icons.close),
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(48),
                          padding: const EdgeInsets.all(12),
                        ),
                      ),
                  ],
                ),
                if (subtitle != null) ...[
                  const Gap(16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: BullText(
                      subtitle,
                      style: context.bullType.body,
                      color: colors.text,
                      textAlign: TextAlign.left,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: instructions
                      .asMap()
                      .entries
                      .map(
                        (entry) => _buildInstructionStep(
                          context,
                          '${entry.key + 1}. ${entry.value}',
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInstructionStep(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: BullText(text, style: context.bullType.body, maxLines: 3),
    );
  }
}
