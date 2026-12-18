import 'dart:async';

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
    this.status,
    this.isSuperuser = false,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? leading;
  final Widget? status;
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
    this.onBack,
    this.appVersion,
    this.appVersionLabel,
    this.onCopyVersion,
    this.copyVersionLabel,
    this.onSevenTapVersion,
    this.onRemainingTapsVersion,
  });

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

  /// Activated after seven rapid taps on the version footer (e.g. superuser).
  final VoidCallback? onSevenTapVersion;

  /// Called with remaining taps (3, 2, 1) starting from the 4th rapid tap.
  final ValueChanged<int>? onRemainingTapsVersion;

  @override
  Widget build(BuildContext context) {
    final version = appVersion;
    final onCopy = onCopyVersion;
    final onSevenTap = onSevenTapVersion;
    final onRemainingTaps = onRemainingTapsVersion;
    final rows = <Widget>[];
    for (final entry in entries) {
      final warningColor = entry.isSuperuser ? context.bull.error : null;
      final status = entry.status;
      final row = BullListRow(
        icon: entry.leading == null ? entry.icon : null,
        leading: entry.leading,
        iconColor: warningColor,
        title: entry.title,
        titleColor: warningColor,
        trailing: status == null
            ? null
            : ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width / 3,
                ),
                child: DefaultTextStyle(
                  style: context.bullType.caption.copyWith(
                    color: context.bull.text,
                  ),
                  textAlign: TextAlign.end,
                  child: status,
                ),
              ),
        showChevron: true,
        onTap: entry.onTap,
      );
      rows.add(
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
      rows: [if (rows.isNotEmpty) BullListGroup(children: rows)],
      footer: version == null
          ? null
          : BottomAppBar(
              height: 72,
              padding: EdgeInsets.zero,
              color: context.bull.transparent,
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: onCopy == null && onSevenTap == null
                      ? Text(
                          version,
                          style: context.bullType.caption.copyWith(
                            color: context.bull.textMuted,
                          ),
                        )
                      : _VersionFooterButton(
                          version: version,
                          copyVersionLabel: copyVersionLabel,
                          onCopy: onCopy,
                          onSevenTap: onSevenTap,
                          onRemainingTaps: onRemainingTaps,
                        ),
                ),
              ),
            ),
    );
  }
}

class _VersionFooterButton extends StatefulWidget {
  const _VersionFooterButton({
    required this.version,
    this.copyVersionLabel,
    this.onCopy,
    this.onSevenTap,
    this.onRemainingTaps,
  });

  final String version;
  final String? copyVersionLabel;
  final VoidCallback? onCopy;
  final VoidCallback? onSevenTap;
  final ValueChanged<int>? onRemainingTaps;

  @override
  State<_VersionFooterButton> createState() => _VersionFooterButtonState();
}

class _VersionFooterButtonState extends State<_VersionFooterButton> {
  int _tapCount = 0;
  Timer? _resetTimer;

  void _handleTap() {
    final onSevenTap = widget.onSevenTap;
    if (onSevenTap == null) return;
    _resetTimer?.cancel();
    final count = ++_tapCount;
    if (count == 7) {
      _tapCount = 0;
      onSevenTap();
    } else {
      if (count >= 4) {
        widget.onRemainingTaps?.call(7 - count);
      }
      _resetTimer = Timer(const Duration(seconds: 2), () => _tapCount = 0);
    }
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: widget.onSevenTap == null ? null : _handleTap,
    onLongPress: widget.onCopy,
    style: TextButton.styleFrom(
      minimumSize: const Size(BullSizes.touchTarget, BullSizes.touchTarget),
      foregroundColor: context.bull.textMuted,
      textStyle: context.bullType.caption,
    ),
    child: Text(
      widget.version,
      semanticsLabel: widget.copyVersionLabel == null
          ? null
          : '${widget.copyVersionLabel}, ${widget.version}',
    ),
  );
}
