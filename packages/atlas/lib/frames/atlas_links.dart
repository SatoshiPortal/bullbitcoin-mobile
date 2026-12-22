import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/atlas_navigation.dart';
import 'package:atlas/atlas_navigation.g.dart';
import 'package:atlas/viewer/atlas_navigation_feedback.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:atlas/atlas_navigation.dart' show AtlasNavigationAction;

/// The manifest entry declared with [id], or null when the manifest has none.
AtlasEntry? atlasEntryById(String id) {
  for (final entry in atlasEntries) {
    if (entry.id == id) return entry;
  }
  return null;
}

/// Following a manifest link from inside a frame.
///
/// A frame mounts its page in a nested router that also knows every other
/// framed page (see `AtlasNavigableFrame`), so a control that names another
/// entry pushes that entry's path in the same phone and the reviewer keeps the
/// screen they came from: [back] pops it, [open] goes forward.
///
/// A target the atlas does not frame still reports its path, through the
/// frame's `_UnframedLocation`, instead of leaving the tap without an effect.
abstract final class AtlasLink {
  /// Follows only a route or overlay verified by the build-time app scan.
  static void follow(
    BuildContext context,
    AtlasNavigationAction action, {
    Map<String, String> pathParameters = const {},
    Object? extra,
    VoidCallback? onOverlay,
  }) {
    switch (atlasNavigation[action]) {
      case (
            :final kind,
            status: AtlasNavigationStatus.resolved,
            target: final id?,
          )
          when kind == AtlasNavigationKind.push ||
              kind == AtlasNavigationKind.replace ||
              kind == AtlasNavigationKind.go:
        final path = atlasEntryById(id)?.path;
        if (path == null ||
            RegExp(r':(\w+)')
                .allMatches(path)
                .any((match) => pathParameters[match[1]]?.isNotEmpty != true)) {
          break;
        }
        final location = locationOf(id, pathParameters: pathParameters);
        final router = GoRouter.of(context);
        switch (kind) {
          case AtlasNavigationKind.push:
            router.push<void>(location, extra: extra);
          case AtlasNavigationKind.replace:
            router.replace<void>(location, extra: extra);
          default:
            router.go(location, extra: extra);
        }
        return;
      case (
            kind: AtlasNavigationKind.overlay,
            status: AtlasNavigationStatus.resolved,
            target: 'NfcSessionSheet',
          )
          when onOverlay != null:
        onOverlay();
        return;
      default:
        break;
    }
    showAtlasNavigationUnavailable(context);
  }

  /// Shows the manifest entry [entryId], pushed over the current page.
  ///
  /// Throws when the id is not a manifest route with a path: a link is written
  /// against the manifest, and a renamed or shell entry is a bug in the frame.
  static void open(
    BuildContext context,
    String entryId, {
    Map<String, String> pathParameters = const {},
    Map<String, String> queryParameters = const {},
  }) => GoRouter.of(context).push(
    Uri.parse(locationOf(entryId, pathParameters: pathParameters))
        .replace(
          queryParameters: queryParameters.isEmpty ? null : queryParameters,
        )
        .toString(),
  );

  /// Expands a manifest route's parameters for links and initial locations.
  static String locationOf(
    String entryId, {
    Map<String, String> pathParameters = const {},
  }) {
    final path = atlasEntryById(entryId)?.path;
    if (path == null) {
      throw StateError(
        '$entryId is not a manifest route with a path, so a frame cannot '
        'link to it.',
      );
    }
    return path.replaceAllMapped(RegExp(r':(\w+)'), (match) {
      final value = pathParameters[match[1]];
      if (value == null || value.isEmpty) {
        throw StateError('Missing ${match[0]} for atlas entry $entryId.');
      }
      return Uri.encodeComponent(value);
    });
  }

  /// Pops the frame's nested router, back to the page it was pushed from.
  ///
  /// A frame opened directly has nothing beneath it. It may declare a
  /// manifest fallback for a known parent; otherwise it stays on the page.
  static void back(BuildContext context, {String? fallbackEntryId}) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else if (fallbackEntryId != null) {
      router.go(locationOf(fallbackEntryId));
    }
  }
}
