import 'package:material_ui/material_ui.dart';

/// Owns a fixture's editable text, without making it a payment input.
class AtlasAmountPreview extends StatefulWidget {
  /// Null leaves the field empty, as a screen the user has not typed in.
  final int? initialSat;
  final bool editable;
  final Widget Function(TextEditingController?) builder;

  const AtlasAmountPreview({
    required this.initialSat,
    required this.editable,
    required this.builder,
    super.key,
  });

  @override
  State<AtlasAmountPreview> createState() => _AtlasAmountPreviewState();
}

class _AtlasAmountPreviewState extends State<AtlasAmountPreview> {
  late final _controller = widget.editable
      ? TextEditingController(text: widget.initialSat?.toString() ?? '')
      : null;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}
