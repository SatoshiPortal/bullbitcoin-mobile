import 'package:material_ui/material_ui.dart';

/// Invokes [onReady] once the enclosing [ModalRoute] has finished its entrance
/// transition (or immediately if no transition is in progress), preventing
/// heavy database/sync work from competing with push-transition frames.
class BullAfterRouteTransition extends StatefulWidget {
  const BullAfterRouteTransition({
    super.key,
    required this.onReady,
    required this.child,
  });

  final VoidCallback onReady;
  final Widget child;

  @override
  State<BullAfterRouteTransition> createState() =>
      _BullAfterRouteTransitionState();
}

class _BullAfterRouteTransitionState extends State<BullAfterRouteTransition> {
  Animation<double>? _routeAnimation;
  bool _fired = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fired) return;
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || animation.status == AnimationStatus.completed) {
      _fire();
    } else if (_routeAnimation != animation) {
      _routeAnimation?.removeStatusListener(_onStatus);
      _routeAnimation = animation;
      animation.addStatusListener(_onStatus);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_fired) {
      _routeAnimation?.removeStatusListener(_onStatus);
      _fire();
    }
  }

  void _fire() {
    if (_fired) return;
    _fired = true;
    widget.onReady();
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
