import 'package:atlas/viewer/atlas_viewer.dart';
import 'package:atlas/frames/atlas_theme_control.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:coins_pages/coins_pages.dart' show CoinsLocalizations;
import 'package:material_ui/material_ui.dart';

/// Extracts the requested manifest entry id from [uri]'s `entry` query
/// parameter (`atlas/?entry=<id>`), returning `null` when absent, blank or
/// malformed.
String? atlasEntryIdFromUri(Uri uri) {
  if (uri.query.isEmpty) return null;
  for (final pair in uri.query.split('&')) {
    final eq = pair.indexOf('=');
    final rawKey = eq == -1 ? pair : pair.substring(0, eq);
    final String key;
    try {
      key = Uri.decodeQueryComponent(rawKey);
    } on FormatException {
      continue;
    }
    if (key != 'entry') continue;
    final rawValue = eq == -1 ? '' : pair.substring(eq + 1);
    final String decoded;
    try {
      decoded = Uri.decodeQueryComponent(rawValue).trim();
    } on FormatException {
      return null;
    }
    return decoded.isEmpty ? null : decoded;
  }
  return null;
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
  var _themeType = AppThemeType.dark;
  late final String? _initialEntryId =
      widget.initialEntryId ?? atlasEntryIdFromUri(Uri.base);

  void _setDark(bool dark) => setState(
    () => _themeType = dark ? AppThemeType.dark : AppThemeType.light,
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bull Bitcoin app atlas',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(_themeType),
      localizationsDelegates: const [
        CoinsLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      home: AtlasThemeControl(
        setDark: _setDark,
        child: AtlasViewer(
          themeType: _themeType,
          onToggleTheme: () => _setDark(_themeType == AppThemeType.light),
          initialEntryId: _initialEntryId,
        ),
      ),
    );
  }
}
