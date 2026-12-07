import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Colour of the dot and badge that carry an entry's manifest status.
///
/// The three statuses are semantic, not decorative: `covered` means the atlas
/// can present the screen, `placeholder` and `excluded` say why it cannot.
Color atlasStatusColor(BuildContext context, String status) {
  final colors = context.appColors;
  return switch (status) {
    'covered' => colors.success,
    'placeholder' => colors.warning,
    'excluded' => colors.error,
    _ => colors.outline,
  };
}

/// A status dot followed by its label.
class AtlasStatusBadge extends StatelessWidget {
  const AtlasStatusBadge({
    required this.status,
    this.compact = true,
    super.key,
  });

  final String status;

  /// Compact draws only the dot; otherwise the dot is followed by the status.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = atlasStatusColor(context, status);
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    if (compact) {
      return Tooltip(message: status, child: dot);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot,
        const SizedBox(width: 6),
        Text(
          status,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
