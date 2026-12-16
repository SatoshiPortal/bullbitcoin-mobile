import 'package:material_ui/material_ui.dart';

/// Lets the active pull indicator own progress feedback until its line fades.
class BullRefreshScope extends InheritedWidget {
  final bool suppressProgress;
  final BullRefreshActivity? sharedActivity;

  const BullRefreshScope({
    required this.suppressProgress,
    this.sharedActivity,
    required super.child,
    super.key,
  });

  /// Shares refresh activity with sibling progress bars, such as an app bar.
  static Widget share({required Widget child}) =>
      _SharedRefreshScope(child: child);

  static BullRefreshScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BullRefreshScope>();

  @override
  bool updateShouldNotify(BullRefreshScope oldWidget) =>
      suppressProgress != oldWidget.suppressProgress ||
      sharedActivity != oldWidget.sharedActivity;
}

/// Coordinates the scroll body's indicator with progress elsewhere on a page.
final class BullRefreshActivity extends ChangeNotifier {
  final _active = <Object>{};
  bool _disposed = false;

  bool get isActive => _active.isNotEmpty;

  void setActive(Object source, bool active) {
    if (_disposed) return;
    final wasActive = isActive;
    if (active) {
      _active.add(source);
    } else {
      _active.remove(source);
    }
    if (wasActive != isActive) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _SharedRefreshScope extends StatefulWidget {
  const _SharedRefreshScope({required this.child});

  final Widget child;

  @override
  State<_SharedRefreshScope> createState() => _SharedRefreshScopeState();
}

class _SharedRefreshScopeState extends State<_SharedRefreshScope> {
  final _activity = BullRefreshActivity();

  @override
  void dispose() {
    _activity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parentSuppresses =
        BullRefreshScope.of(context)?.suppressProgress ?? false;
    return ListenableBuilder(
      listenable: _activity,
      builder: (_, _) => BullRefreshScope(
        suppressProgress: parentSuppresses || _activity.isActive,
        sharedActivity: _activity,
        child: widget.child,
      ),
    );
  }
}
