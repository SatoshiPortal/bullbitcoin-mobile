import 'package:gif/gif.dart';
import 'package:material_ui/material_ui.dart';

/// The single-play animated illustration on a success screen.
class BullSuccessAnimation extends StatelessWidget {
  final ImageProvider image;

  const BullSuccessAnimation({super.key, required this.image});

  @override
  Widget build(BuildContext context) =>
      Gif(image: image, autostart: Autostart.once, height: 200, width: 200);
}
