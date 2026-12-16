import 'package:material_ui/material_ui.dart';

/// Lets a settings preview use the same theme control as the viewer toolbar.
class AtlasThemeControl extends InheritedWidget {
  final ValueChanged<bool> setDark;

  const AtlasThemeControl({
    required this.setDark,
    required super.child,
    super.key,
  });

  static ValueChanged<bool>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AtlasThemeControl>()?.setDark;

  @override
  bool updateShouldNotify(AtlasThemeControl oldWidget) =>
      setDark != oldWidget.setDark;
}
