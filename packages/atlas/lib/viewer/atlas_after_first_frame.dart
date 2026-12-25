import 'package:material_ui/material_ui.dart';

/// Runs [onFirstFrame] once, after the first frame its [child] is mounted in.
///
/// The app opens a sheet over a route when the route asks for it (the export
/// sheet over Activity); a frame has no state of its own, so it hands that
/// one-shot to this infrastructure widget. It renders nothing itself.
class AtlasAfterFirstFrame extends StatefulWidget {
  final void Function(BuildContext context)? onFirstFrame;
  final Widget child;

  const AtlasAfterFirstFrame({
    required this.onFirstFrame,
    required this.child,
    super.key,
  });

  @override
  State<AtlasAfterFirstFrame> createState() => _AtlasAfterFirstFrameState();
}

class _AtlasAfterFirstFrameState extends State<AtlasAfterFirstFrame> {
  @override
  void initState() {
    super.initState();
    final run = widget.onFirstFrame;
    if (run == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
