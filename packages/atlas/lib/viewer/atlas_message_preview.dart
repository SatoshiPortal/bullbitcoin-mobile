import 'package:material_ui/material_ui.dart';

/// Owns a fixture's note field and its focus, without making it a payment
/// request: the page reads them, the fixture never listens to them.
class AtlasMessagePreview extends StatefulWidget {
  final String text;
  final Widget Function(TextEditingController, FocusNode) builder;

  const AtlasMessagePreview({
    required this.text,
    required this.builder,
    super.key,
  });

  @override
  State<AtlasMessagePreview> createState() => _AtlasMessagePreviewState();
}

class _AtlasMessagePreviewState extends State<AtlasMessagePreview> {
  late final _controller = TextEditingController(text: widget.text);
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller, _focus);
}
