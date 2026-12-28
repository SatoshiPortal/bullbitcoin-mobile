import 'package:gif/gif.dart';
import 'package:material_ui/material_ui.dart';

/// Bull's cubes: at rest as a stack, cycling through their shapes while
/// [looping]. With reduced motion they stay at rest.
class BullRefreshCubes extends StatefulWidget {
  final bool looping;
  final double size;
  final double opacity;

  const BullRefreshCubes({
    super.key,
    this.looping = false,
    this.size = defaultSize,
    this.opacity = 1,
  });

  static const double defaultSize = 32;

  /// The cubes span 58 of the GIF's 150 pixels; the rest is empty margin,
  /// drawn outside [size] and clipped.
  static const _frameToCubes = 150 / 58;
  static const loopDuration = Duration(milliseconds: 710);
  static const _image = AssetImage(
    'assets/cubes_loading.gif',
    package: 'bull_ui',
  );

  @override
  State<BullRefreshCubes> createState() => _BullRefreshCubesState();
}

class _BullRefreshCubesState extends State<BullRefreshCubes>
    with SingleTickerProviderStateMixin {
  late final GifController _controller = GifController(vsync: this);
  var _loaded = false;
  var _reducedMotion = false;

  bool get _shouldLoop => widget.looping && !_reducedMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion != _reducedMotion) {
      _reducedMotion = reducedMotion;
      _sync();
    }
  }

  @override
  void didUpdateWidget(BullRefreshCubes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.looping != oldWidget.looping) _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _sync() {
    if (!_loaded) return;
    if (_shouldLoop) {
      if (!_controller.isAnimating) {
        _controller.repeat(period: BullRefreshCubes.loopDuration);
      }
    } else {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Opacity(
      opacity: widget.opacity.clamp(0.0, 1.0),
      child: ClipRect(
        child: SizedBox.square(
          dimension: widget.size,
          child: OverflowBox(
            maxWidth: widget.size * BullRefreshCubes._frameToCubes,
            maxHeight: widget.size * BullRefreshCubes._frameToCubes,
            child: Gif(
              image: BullRefreshCubes._image,
              controller: _controller,
              width: widget.size * BullRefreshCubes._frameToCubes,
              height: widget.size * BullRefreshCubes._frameToCubes,
              fit: BoxFit.contain,
              onFetchCompleted: () {
                _loaded = true;
                if (mounted) _sync();
              },
            ),
          ),
        ),
      ),
    ),
  );
}
