import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../domain/watch_settings_service_health_usecase.dart';
import '../settings_menu.dart';

/// The settings hub route.
///
/// Resolves the menu and its labels from the current context, filters the rows
/// that belong on the home screen and renders the presentational
/// [SettingsHubPage]. The service-health stream stays here, so an update
/// repaints one glyph instead of the whole menu.
class AllSettingsView extends StatefulWidget {
  final Stream<SettingsServiceHealth> Function() watchServiceHealth;
  final SettingsMenu Function(BuildContext) menuOf;
  final SettingsLabels Function(BuildContext) labelsOf;
  final void Function(BuildContext) openSearch;

  const AllSettingsView({
    required this.watchServiceHealth,
    required this.menuOf,
    required this.labelsOf,
    required this.openSearch,
  });

  @override
  State<AllSettingsView> createState() => _AllSettingsViewState();
}

class _AllSettingsViewState extends State<AllSettingsView> {
  late final _serviceHealth = widget.watchServiceHealth();

  @override
  Widget build(BuildContext context) {
    final menu = widget.menuOf(context);
    final labels = widget.labelsOf(context);
    final appVersion = menu.appVersion;

    return SettingsHubPage(
      title: labels.title,
      searchHint: labels.searchHint,
      onSearch: () => widget.openSearch(context),
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      entries: [
        for (final item in menu.entries.where((item) => item.showOnHome))
          SettingsHubEntry(
            title: item.title,
            icon: item.icon,
            isSuperuser: item.isSuperuser,
            startsGroup: item.startsHomeGroup,
            leading:
                item.homeIcon ??
                (item.indicatesServiceHealth
                    ? _ServiceHealthIcon(
                        icon: item.icon,
                        health: _serviceHealth,
                      )
                    : null),
            onTap: () => item.open(context),
          ),
      ],
      appVersion: appVersion,
      appVersionLabel: labels.appVersionLabel,
      onCopyVersion: appVersion == null
          ? null
          : () => Clipboard.setData(ClipboardData(text: appVersion)),
    );
  }
}

/// Colours the service-status glyph from its own subscription, so a health
/// update repaints this icon alone instead of rebuilding the whole menu
/// (registry + every entry) on the frame that carries the update.
class _ServiceHealthIcon extends StatelessWidget {
  final IconData icon;
  final Stream<SettingsServiceHealth> health;

  const _ServiceHealthIcon({required this.icon, required this.health});

  @override
  Widget build(BuildContext context) => StreamBuilder<SettingsServiceHealth>(
    stream: health,
    builder: (context, snapshot) => SettingsHealthIcon(
      icon: icon,
      health: switch (snapshot.data) {
        null || SettingsServiceHealth.checking => SettingsEntryHealth.checking,
        SettingsServiceHealth.healthy => SettingsEntryHealth.healthy,
        SettingsServiceHealth.unhealthy => SettingsEntryHealth.unhealthy,
      },
    ),
  );
}
