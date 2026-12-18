import 'package:material_ui/material_ui.dart';
import 'package:bull_ark/bull_ark.dart' show ArkAvailability;
import 'package:silent/silent.dart' show SilentAvailability;

/// Switches that other features own and that appear in Danger Zone only
/// while the developer options are available.
final class DeveloperSwitchesScope extends InheritedNotifier<Listenable> {
  final List<WidgetBuilder> switches;
  final ArkAvailability? ark;
  final SilentAvailability? silent;

  const DeveloperSwitchesScope({
    super.key,
    required this.switches,
    this.ark,
    this.silent,
    super.notifier,
    required super.child,
  });

  static DeveloperSwitchesScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeveloperSwitchesScope>();
}
