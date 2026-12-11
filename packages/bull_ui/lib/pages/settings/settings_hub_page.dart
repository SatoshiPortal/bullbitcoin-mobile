import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The status a settings row can show for a service it talks to.
///
/// The page owns this vocabulary so a caller passes a resolved status instead
/// of a feature enum. A caller that watches a live stream passes
/// [SettingsHubEntry.leading] instead; see there.
enum SettingsEntryHealth { checking, healthy, unhealthy }

/// One row of [SettingsHubPage].
///
/// [leading] is the caller's own glyph and wins over [health]. The app uses it
/// with a widget subscribed to the service-health stream, so an update repaints
/// that one icon instead of the whole menu; [health] is the resolved status for
/// a caller with no stream, such as the dev atlas. [icon] is the row's glyph
/// in every case and colours the status variant.
final class SettingsHubEntry {
  const SettingsHubEntry({
    required this.title,
    required this.icon,
    required this.onTap,
    this.leading,
    this.health,
    this.isSuperuser = false,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? leading;
  final SettingsEntryHealth? health;
  final bool isSuperuser;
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
    this.appVersion,
    this.appVersionLabel,
    this.onCopyVersion,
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

  /// The installed version, shown in the footer; null hides the footer.
  final String? appVersion;

  /// Prefix of the version line, such as `Version `.
  final String? appVersionLabel;

  /// Copies the version, so a support request can quote it. Null when the
  /// caller has nothing to put on the clipboard.
  final VoidCallback? onCopyVersion;

  @override
  Widget build(BuildContext context) {
    final version = appVersion;
    final label = appVersionLabel;
    final onCopy = onCopyVersion;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                const Gap(16),
                BullSearchBar.button(
                  key: const Key('settings-search-bar'),
                  label: searchHint,
                  onTap: onSearch,
                ),
                const Gap(8),
                for (final entry in entries)
                  BullSettingsEntryItem(
                    icon: entry.icon,
                    leading: entry.leading ?? _healthGlyph(context, entry),
                    title: entry.title,
                    isSuperUser: entry.isSuperuser,
                    onTap: entry.onTap,
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        height: 72,
        padding: EdgeInsets.zero,
        color: context.bull.transparent,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (version != null && label != null)
                ListTile(
                  tileColor: context.bull.surfaceContainerHighest,
                  title: Center(
                    child: Text(
                      '$label$version',
                      style: context.bullType.caption.copyWith(
                        color: context.bull.onSurface,
                      ),
                    ),
                  ),
                  onTap: onCopy,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The status colour of a row that carries a resolved [SettingsEntryHealth].
  ///
  /// A row with neither a resolved status nor its own leading glyph gets no
  /// leading widget, so it renders exactly like any other list row.
  Widget? _healthGlyph(BuildContext context, SettingsHubEntry entry) {
    final health = entry.health;
    if (health == null) return null;
    return SettingsHealthIcon(icon: entry.icon, health: health);
  }
}

/// A service glyph tinted by its [health].
///
/// Public so a caller can drive it from its own subscription: the app keeps a
/// widget subscribed to the service-health stream, which repaints this icon
/// alone instead of rebuilding the whole menu on every update.
class SettingsHealthIcon extends StatelessWidget {
  const SettingsHealthIcon({
    super.key,
    required this.icon,
    required this.health,
  });

  /// The row's own glyph, tinted by [health].
  final IconData icon;

  final SettingsEntryHealth health;

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    color: switch (health) {
      SettingsEntryHealth.checking => context.bull.textMuted,
      SettingsEntryHealth.healthy => context.bull.success,
      SettingsEntryHealth.unhealthy => context.bull.error,
    },
  );
}
