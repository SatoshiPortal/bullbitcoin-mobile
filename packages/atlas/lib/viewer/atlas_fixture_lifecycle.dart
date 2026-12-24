import 'package:material_ui/material_ui.dart';

/// Keeps a local interaction separate from the viewer's selected variant.
///
/// A fixture can change in the simulated phone without changing its starting
/// scenario in the viewer. The state follows the route element, not the
/// driver's selection.
final class AtlasFixtureState<T> extends StatefulWidget {
  final Widget Function(BuildContext, T?, ValueChanged<T>) builder;

  const AtlasFixtureState({required this.builder, super.key});

  @override
  State<AtlasFixtureState<T>> createState() => _AtlasFixtureState<T>();
}

class _AtlasFixtureState<T> extends State<AtlasFixtureState<T>> {
  T? _value;

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    _value,
    (value) => setState(() => _value = value),
  );
}

/// Runs an overlay fixture once per mount, after its route can present it.
final class AtlasFixtureMountEffect extends StatefulWidget {
  final Future<void> Function(BuildContext) onMount;
  final Widget child;

  const AtlasFixtureMountEffect({
    required this.onMount,
    required this.child,
    super.key,
  });

  @override
  State<AtlasFixtureMountEffect> createState() =>
      _AtlasFixtureMountEffectState();
}

class _AtlasFixtureMountEffectState extends State<AtlasFixtureMountEffect> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await widget.onMount(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
