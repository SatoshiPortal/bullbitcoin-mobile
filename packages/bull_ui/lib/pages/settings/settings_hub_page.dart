import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The status a settings row can show for a service it talks to.
///
/// The page owns this vocabulary so a caller passes a resolved status instead
/// of a feature enum.
enum SettingsEntryHealth { checking, healthy, unhealthy }

/// One row of [SettingsHubPage].
///
/// The optional [leading] overrides [icon]. The app's service-health stream
/// updates a [SettingsHealthIcon] there without rebuilding the menu.
final class SettingsHubEntry {
  const SettingsHubEntry({
    required this.title,
    required this.icon,
    required this.onTap,
    this.leading,
    this.isSuperuser = false,
    this.startsGroup = false,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? leading;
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

  @override
  Widget build(BuildContext context) {
    final version = appVersion;
    final label = appVersionLabel;
    final onCopy = onCopyVersion;
    return BullScaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        forceMaterialTransparency: true,
        flexibleSpace: BullTopBar(
          title: title,
          onBack: onBack,
          actionIcon: Icons.search,
          actionTooltip: searchHint,
          onAction: onSearch,
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                const Gap(BullSpacing.md),
                for (final entry in entries) ...[
                  if (entry.startsGroup) const Gap(BullSpacing.lg),
                  BullSettingsEntryItem(
                    icon: entry.icon,
                    leading: entry.leading,
                    title: entry.title,
                    iconColor: entry.isSuperuser && entry.startsGroup
                        ? context.bull.warning
                        : null,
                    isSuperUser: entry.isSuperuser && !entry.startsGroup,
                    onTap: entry.onTap,
                  ),
                ],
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
