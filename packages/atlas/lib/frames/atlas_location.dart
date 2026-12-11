import 'package:material_ui/material_ui.dart';

/// How a frame tells the viewer where the phone went.
///
/// The phone runs its own nested router (see `AtlasNavigableFrame`), so a link
/// tapped inside a page is invisible to the viewer around it. The viewer
/// provides this scope above the frame; a frame reports the location it lands
/// on, and the viewer follows it in the flow rail and the entry list. Frames
/// stay plain widgets: none of them takes a callback for this.
class AtlasPhoneLocation extends InheritedWidget {
  const AtlasPhoneLocation({
    required this.onLocation,
    required super.child,
    super.key,
  });

  /// Called with the nested router's path after a navigation inside the phone.
  final ValueChanged<String> onLocation;

  /// The nearest report sink, or null when a frame is pumped on its own.
  ///
  /// Reads the inherited widget without subscribing: a frame reports from a
  /// router listener, outside any build, where a dependency would be wrong.
  static ValueChanged<String>? maybeOnLocation(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AtlasPhoneLocation>()?.onLocation;

  @override
  bool updateShouldNotify(AtlasPhoneLocation oldWidget) =>
      oldWidget.onLocation != onLocation;
}
