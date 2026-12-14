import 'package:atlas/viewer/atlas_viewer.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Extracts the requested manifest entry id from [uri]'s `entry` query
/// parameter, returning `null` when absent or blank.
///
/// Checks [Uri.queryParameters] first (`atlas/?entry=<id>`) and falls back to
/// any query inside [Uri.fragment] (`atlas/#/?entry=<id>`).
String? atlasEntryIdFromUri(Uri uri) {
  final raw =
      uri.queryParameters['entry'] ??
      Uri.tryParse(uri.fragment)?.queryParameters['entry'];
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

/// The dev-only app atlas: every routing-table entry, grouped by flow, each in
/// a phone frame.
///
/// Launch with `fvm flutter run -d linux` from this package (or
/// `make atlas-run`). It has no app bootstrap, no locator and no native
/// wallet: it reads the committed registry generated from
/// `packages/atlas/manifest.yaml` and renders a real app screen only for the
/// entries that have a frame.
class AtlasApp extends StatefulWidget {
  const AtlasApp({this.initialEntryId, super.key});

  /// Optional manifest entry id to open on startup.
  ///
  /// When omitted, reads the `entry` query parameter from [Uri.base] (used by
  /// the web build when linked as `atlas/?entry=<id>`).
  final String? initialEntryId;

  @override
  State<AtlasApp> createState() => _AtlasAppState();
}

class _AtlasAppState extends State<AtlasApp> {
  var _themeType = AppThemeType.light;
  late final String? _initialEntryId =
      widget.initialEntryId ?? atlasEntryIdFromUri(Uri.base);

  void _toggleTheme() => setState(
    () => _themeType = _themeType == AppThemeType.light
        ? AppThemeType.dark
        : AppThemeType.light,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bull Bitcoin app atlas',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(_themeType),
      home: AtlasViewer(
        themeType: _themeType,
        onToggleTheme: _toggleTheme,
        initialEntryId: _initialEntryId,
      ),
    );
  }
}
