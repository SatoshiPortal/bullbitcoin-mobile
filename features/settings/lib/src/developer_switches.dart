import 'package:material_ui/material_ui.dart';

/// Switches that other features own and that appear in the app settings only
/// while the developer options are available.
final class DeveloperSwitchesScope extends InheritedWidget {
  final List<WidgetBuilder> switches;

  const DeveloperSwitchesScope({
    super.key,
    required this.switches,
    required super.child,
  });

  static List<WidgetBuilder> of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DeveloperSwitchesScope>()
          ?.switches ??
      const [];

  @override
  bool updateShouldNotify(DeveloperSwitchesScope oldWidget) =>
      !identical(switches, oldWidget.switches);
}
