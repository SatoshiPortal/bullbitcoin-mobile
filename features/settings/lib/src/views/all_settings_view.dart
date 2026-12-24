import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show SettingsInlineLabel, copyWithFeedback;
import 'package:settings_pages/settings_pages.dart'
    show SettingsHubEntry, SettingsHubPage;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../generated/l10n/settings_localizations.dart';
import '../domain/watch_settings_service_health_usecase.dart';
import '../settings.dart';
import '../settings_menu.dart';

/// The settings hub route.
///
/// Resolves the menu and its labels from the current context, filters the rows
/// that belong on the home screen and renders the presentational
/// [SettingsHubPage]. The service-health stream stays here, so an update
/// repaints one status label instead of the whole menu.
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
            leading: item.homeIcon,
            status: item.indicatesServiceHealth && item.homeIcon == null
                ? _ServiceHealthLabel(health: _serviceHealth, labels: labels)
                : switch (item.homeStatus) {
                    final status? => SettingsInlineLabel(status),
                    null => null,
                  },
            onTap: () => item.open(context),
          ),
      ],
      appVersion: appVersion,
      appVersionLabel: labels.appVersionLabel,
      copyVersionLabel: labels.copyVersionLabel,
      onCopyVersion: appVersion == null
          ? null
          : () {
              final loc = Localizations.of<SettingsLocalizations>(
                context,
                SettingsLocalizations,
              );
              if (loc != null) {
                unawaited(
                  copyWithFeedback(context, appVersion, loc.copiedToClipboard),
                );
              } else {
                unawaited(Clipboard.setData(ClipboardData(text: appVersion)));
              }
            },
      onSevenTapVersion: appVersion == null
          ? null
          : () => Settings.toggleSuperuserFromLogo(context),
      onRemainingTapsVersion: appVersion == null
          ? null
          : (remaining) =>
                Settings.notifySuperuserCountdown(context, remaining),
    );
  }
}

/// Updates the status copy from its own subscription, so a health
/// update repaints this label alone instead of rebuilding the whole menu
/// (registry + every entry) on the frame that carries the update.
class _ServiceHealthLabel extends StatelessWidget {
  final Stream<SettingsServiceHealth> health;
  final SettingsLabels labels;

  const _ServiceHealthLabel({required this.health, required this.labels});

  @override
  Widget build(BuildContext context) => StreamBuilder<SettingsServiceHealth>(
    stream: health,
    builder: (context, snapshot) => SettingsInlineLabel(switch (snapshot.data) {
      null || SettingsServiceHealth.checking => labels.healthChecking,
      SettingsServiceHealth.healthy => labels.healthOperational,
      SettingsServiceHealth.unhealthy => labels.healthDegraded,
    }),
  );
}
