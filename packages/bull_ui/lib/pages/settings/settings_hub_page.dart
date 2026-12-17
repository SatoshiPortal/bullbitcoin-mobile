import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_list_page.dart';

/// One row of [SettingsHubPage].
final class SettingsHubEntry {
  const SettingsHubEntry({
    required this.title,
    required this.icon,
    required this.onTap,
    this.leading,
    this.subtitle,
    this.status,
    this.isSuperuser = false,
    this.startsGroup = false,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? leading;
  final String? subtitle;
  final Widget? status;
  final bool isSuperuser;
  final bool startsGroup;
}

/// The settings hub as a pure page: one search entry point, the home rows and
/// the app version.
///
/// The owning feature resolves the menu (titles, icons, confidence level,
/// targets) and the labels, and keeps the navigation: a row's [SettingsHubEntry.onTap]
/// is whatever the feature does for it. Nothing here reads a registry, a bloc
/// or a service status stream.
class SettingsHubPage extends StatelessWidget {
  const SettingsHubPage({
    super.key,
    required this.title,
    required this.entries,
    required this.searchHint,
    required this.onSearch,
    this.onBack,
    this.appVersion,
    this.appVersionLabel,
    this.onCopyVersion,
    this.copyVersionLabel,
    this.superuserTitle,
  }) : assert(
         appVersion == null || appVersionLabel != null,
         'The version line needs its label',
       );

  /// Screen title.
  final String title;

  /// The rows to show, in order, already filtered by the feature.
  final List<SettingsHubEntry> entries;

  /// Label of the search entry point.
  final String searchHint;

  /// Opens the settings search screen.
  final VoidCallback onSearch;
  final VoidCallback? onBack;

  /// The installed version, shown in the footer; null hides the footer.
  final String? appVersion;

  /// Prefix of the version line, such as `Version `.
  final String? appVersionLabel;

  /// Copies the version, so a support request can quote it. Null when the
  /// caller has nothing to put on the clipboard.
  final VoidCallback? onCopyVersion;
  final String? copyVersionLabel;
  final String? superuserTitle;

  @override
  Widget build(BuildContext context) {
    final version = appVersion;
    final label = appVersionLabel;
    final onCopy = onCopyVersion;
    final primary = <Widget>[];
    final information = <Widget>[];
    final warnings = <Widget>[];
    var group = primary;
    for (final entry in entries) {
      if (entry.isSuperuser) {
        warnings.add(
          BullListRow(
            icon: entry.icon,
            iconColor: context.bull.error,
            titleColor: context.bull.error,
            title: entry.title,
            subtitle: entry.subtitle,
            density: BullListRowDensity.tall,
            onTap: entry.onTap,
          ),
        );
        continue;
      }
      if (entry.startsGroup) group = information;
      final status = entry.status;
      final row = BullListRow(
        icon: entry.leading == null ? entry.icon : null,
        leading: entry.leading,
        title: entry.title,
        subtitle: entry.subtitle,
        trailing: status == null
            ? null
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width / 3,
                ),
                child: DefaultTextStyle(
                  style: context.bullType.label.copyWith(
                    color: context.bull.textMuted,
                  ),
                  textAlign: TextAlign.end,
                  child: status,
                ),
              ),
        density: entry.subtitle == null
            ? BullListRowDensity.standard
            : BullListRowDensity.tall,
        showChevron: true,
        onTap: entry.onTap,
      );
      group.add(
        entry.status == null
            ? row
            : MergeSemantics(child: Semantics(button: true, child: row)),
      );
    }
    return SettingsListPage(
      title: title,
      onBack: onBack,
      onSearch: onSearch,
      searchLabel: searchHint,
      spacing: BullSpacing.lg,
      rows: [
        if (primary.isNotEmpty) BullListGroup(children: primary),
        if (information.isNotEmpty) BullListGroup(children: information),
        if (warnings.isNotEmpty)
          if (superuserTitle case final heading?)
            SettingsListSection(title: heading, warning: true, rows: warnings)
          else
            BullListGroup(children: warnings),
      ],
      footer: version == null || label == null
          ? null
          : BottomAppBar(
              height: 72,
              padding: EdgeInsets.zero,
              color: context.bull.transparent,
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: onCopy == null
                      ? Text(
                          '$label$version',
                          style: context.bullType.caption.copyWith(
                            color: context.bull.textMuted,
                          ),
                        )
                      : TextButton.icon(
                          onPressed: onCopy,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, BullSizes.touchTarget),
                            foregroundColor: context.bull.textMuted,
                            textStyle: context.bullType.caption,
                          ),
                          icon: const Icon(Icons.copy_outlined, size: 16),
                          label: Text(
                            '$label$version',
                            semanticsLabel: copyVersionLabel == null
                                ? null
                                : '$copyVersionLabel, $version',
                          ),
                        ),
                ),
              ),
            ),
    );
  }
}
