import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, bullUiLocalizationsDelegates, BullTypographyX;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Mounts a `bull_pages` page the way the app mounts its real route.
///
/// A page is presentational, but the app still runs it under a `MaterialApp`
/// that supplies the design system's theme and localizations, inside a
/// `GoRouter` whose location is the entry's own path. This frame provides the
/// same three things, so the page's `context.go`, `GoRouterState.of` and
/// `BullUiLocalizations.of` lookups resolve instead of throwing:
///
/// * the atlas theme, so the viewer's light/dark toggle reaches the page;
/// * the bull_ui localizations, in English;
/// * a nested router at [AtlasEntry.path] that also mounts every other framed
///   page, so `AtlasLink.open` can walk the flow inside the phone.
///
/// A navigation the atlas cannot follow lands on [_UnframedLocation] rather
/// than silently staying on the page, so a reviewer sees that the control went
/// somewhere the atlas does not frame.
class AtlasNavigableFrame extends StatefulWidget {
  const AtlasNavigableFrame({
    required this.entry,
    required this.builder,
    super.key,
  });

  /// The manifest entry the page is framed for.
  ///
  /// Its [AtlasEntry.path] becomes the nested router's location, so the page
  /// sees the path it has in the app.
  final AtlasEntry entry;

  /// Builds the page inside the nested route.
  final WidgetBuilder builder;

  @override
  State<AtlasNavigableFrame> createState() => _AtlasNavigableFrameState();
}

class _AtlasNavigableFrameState extends State<AtlasNavigableFrame> {
  late final String _location = _pathOf(widget.entry);
  late final GoRouter _router = GoRouter(
    initialLocation: _location,
    routes: [
      GoRoute(
        path: _location,
        builder: (context, _) => widget.builder(context),
      ),
      ..._linkedRoutes(_location),
    ],
    errorBuilder: (context, state) =>
        _UnframedLocation(location: state.uri.path),
  );

  /// The other framed pages, so a link inside the phone can reach them.
  ///
  /// A frame's control names a manifest id; `AtlasLink.open` pushes that
  /// entry's path. Mounting every page frame here keeps the phone on one
  /// router while the reviewer walks the flow, and a target that has no frame
  /// still lands on [_UnframedLocation] with its path.
  static List<RouteBase> _linkedRoutes(String current) {
    final routes = <RouteBase>[];
    for (final MapEntry(key: id, value: build) in atlasPageFrames.entries) {
      final entry = atlasEntryById(id);
      final path = entry?.path;
      if (entry == null || path == null || path == current) continue;
      routes.add(GoRoute(path: path, builder: (context, _) => build(entry)));
    }
    return routes;
  }

  static String _pathOf(AtlasEntry entry) {
    final path = entry.path;
    if (path == null) {
      throw StateError(
        '${entry.id} declares no path, so it has no route to frame. Only a '
        'route entry can be framed with a nested router.',
      );
    }
    return path;
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: Theme.of(context),
      locale: const Locale('en'),
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      routerConfig: _router,
    );
  }
}

/// What the frame shows when the page navigates outside the framed route.
class _UnframedLocation extends StatelessWidget {
  const _UnframedLocation({required this.location});

  final String location;

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Not framed by the atlas', style: context.bullType.label),
              const SizedBox(height: 6),
              Text(
                location,
                textAlign: TextAlign.center,
                style: context.bullType.label.copyWith(
                  fontWeight: FontWeight.w400,
                ),
              ),
              // A pushed target keeps the route it came from, so the reviewer
              // can return to the framed page that linked here.
              if (router.canPop()) ...[
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => AtlasLink.back(context),
                  child: const Text('Back'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
