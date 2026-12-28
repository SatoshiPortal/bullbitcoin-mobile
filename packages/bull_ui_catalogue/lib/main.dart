import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullTypographyX, BullUiLocalizations, bullUiLocalizationsDelegates;
import 'package:material_ui/material_ui.dart';
import 'package:overview_pages/overview_pages.dart' show OverviewLocalizations;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:url_launcher/link.dart';
import 'package:widgetbook/widgetbook.dart' hide ThemeMode;

import 'catalogue_components.dart';
import 'catalogue_theme.dart';

void main() => runWidgetbook(catalogueConfig());

Config catalogueConfig({String initialRoute = '/', Uri? pageUri}) => Config(
  themeMode: ThemeMode.dark,
  darkTheme: _catalogueShellTheme(),
  components: catalogueComponents(),
  initialRoute: initialRoute,
  home: _CatalogueHome(pageUri: pageUri ?? Uri.base),
  integrations: [_PublishedCatalogueLinks()],
  addons: [
    LocaleAddon(BullUiLocalizations.supportedLocales, const [
      ReceiveLocalizations.delegate,
      OverviewLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ]),
    MaterialThemeAddon({
      'Dark': catalogueThemeData(Brightness.dark),
      'Light': catalogueThemeData(Brightness.light),
    }),
    TextScaleAddon(),
  ],
);

ThemeData _catalogueShellTheme() {
  final theme = AppTheme.themeData(AppThemeType.dark);
  final scheme = theme.colorScheme;
  final ink = scheme.onSurface;
  // Keep the chrome's labels and thin indicators legible independently of
  // the selected preview theme.
  return theme.copyWith(
    colorScheme: scheme.copyWith(primary: AppColors.dark.primaryText),
    tabBarTheme: theme.tabBarTheme.copyWith(
      labelColor: ink,
      unselectedLabelColor: scheme.onSurfaceVariant,
      indicatorColor: AppColors.dark.primaryText,
    ),
    hoverColor: ink.withValues(alpha: 0.08),
    focusColor: ink.withValues(alpha: 0.14),
    iconTheme: IconThemeData(color: ink),
  );
}

/// Published URLs use Widgetbook 3 slugs. The v4 router instead selects a
/// story by its case-sensitive labelled path, including category brackets.
final class _PublishedCatalogueLinks extends Integration {
  Map<String, String> _paths = const {};

  @override
  void onInit(WidgetbookState state) {
    _paths = {
      for (final component in state.config.components)
        for (final story in component.stories)
          _publishedPath(component.path, component.name, story.name):
              story.path,
    };
    onChange(state);
  }

  @override
  void onChange(WidgetbookState state) {
    if (_paths[state.path] case final path?) state.path = path;
  }

  String _publishedPath(String path, String component, String story) => [
    if (path.isNotEmpty)
      for (final part in path.split('/'))
        if (part.startsWith('[') && part.endsWith(']'))
          part.substring(1, part.length - 1)
        else
          part,
    component,
    story,
  ].join('/').replaceAll(' ', '-').toLowerCase();
}

class _CatalogueHome extends StatelessWidget {
  final Uri pageUri;

  const _CatalogueHome({required this.pageUri});

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    final atlas = _publishedAtlasUri(pageUri);
    return Material(
      color: colors.background,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Builder(
                  builder: (context) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'UI component catalogue',
                          style: context.bullType.pageTitle,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Select a component from the navigation tree to explore its states and settings.',
                        style: context.bullType.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      if (atlas != null) ...[
                        const SizedBox(height: 8),
                        Link(
                          uri: atlas,
                          builder: (context, followLink) => TextButton(
                            onPressed: followLink,
                            style: TextButton.styleFrom(
                              foregroundColor: colors.primaryText,
                              minimumSize: const Size(48, 48),
                              padding: EdgeInsets.zero,
                              textStyle: context.bullType.body.copyWith(
                                decoration: TextDecoration.underline,
                              ),
                            ),
                            child: const Text(
                              'Explore full pages in the Atlas',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Uri? _publishedAtlasUri(Uri pageUri) {
  // The docs site publishes sibling surfaces under the same Pages prefix.
  // Standalone Widgetbook serves the catalogue at the origin root.
  final catalogue = pageUri.pathSegments.lastIndexOf('catalogue');
  if (catalogue < 0 ||
      !(pageUri.isScheme('https') || pageUri.isScheme('http'))) {
    return null;
  }
  return pageUri.resolveUri(
    Uri(
      pathSegments: ['', ...pageUri.pathSegments.take(catalogue), 'atlas', ''],
    ),
  );
}
