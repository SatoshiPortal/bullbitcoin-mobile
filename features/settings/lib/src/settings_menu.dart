import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show InheritedNotifier;

typedef SettingsMenu = ({List<SettingsEntry> entries, String? appVersion});

typedef SettingsLabels = ({
  String title,
  String searchHint,
  String searchStartTyping,
  String searchNoResults,
  String appVersionLabel,
  String copyVersionLabel,
  String superuserTitle,
  String healthChecking,
  String healthOperational,
  String healthDegraded,
});

final class SettingsEntry {
  final String id;
  final String title;
  final String? subtitle;
  final List<String> breadcrumbs;
  final IconData icon;
  final void Function(BuildContext) open;
  final List<String> keywords;
  final bool showOnHome;
  final bool isSuperuser;
  final bool indicatesServiceHealth;
  final bool startsHomeGroup;
  final Widget? homeIcon;

  const SettingsEntry({
    required this.id,
    required this.title,
    this.subtitle,
    required this.breadcrumbs,
    required this.icon,
    required this.open,
    this.keywords = const [],
    this.showOnHome = false,
    this.isSuperuser = false,
    this.indicatesServiceHealth = false,
    this.startsHomeGroup = false,
    this.homeIcon,
  });
}

/// Keeps search synchronized with the backup owner's effective availability.
final class SettingsAvailabilityScope
    extends InheritedNotifier<ValueListenable<bool>> {
  const SettingsAvailabilityScope({
    super.key,
    required ValueListenable<bool> dataBackup,
    required super.child,
  }) : super(notifier: dataBackup);

  ValueListenable<bool>? get dataBackup => notifier;

  static SettingsAvailabilityScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsAvailabilityScope>();
}
