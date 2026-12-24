import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_catalogue_copy.dart';
import 'package:atlas/frames/settings_catalogue_fixture.dart';
import 'package:settings_pages/settings_pages.dart'
    show SettingsLocalizations, SettingsSearchPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

class SettingsSearchFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsSearchFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      final accountReady = settingsAccountReady(context);
      final query = GoRouterState.of(context).uri.queryParameters;
      final experimental = query['experimental'] == 'true';
      final regtest = settingsFixtureRegtest(context);
      final superuser = query['superuser'] == 'true';
      final silent = silentPaymentsSettingsEntry(context);
      final metadataAvailable =
          superuser && experimental && query['dataBackupAvailable'] == 'true';
      return SettingsSearchPage(
        title: copy.settingsScreenTitle,
        hint: copy.settingsSearchHint,
        startTyping: copy.settingsSearchStartTyping,
        noResults: copy.settingsSearchNoResults,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        search: (query) => [
          for (final item in rankTextSearch(
            [
              ...settingsCatalogue,
              if (metadataAvailable) metadataSettingsEntry,
              if (superuser && regtest) arkSettingsEntry,
              if (superuser && experimental && !regtest) silent,
            ],
            query,
            title: (item) => settingsCatalogueCopy(copy, item.title),
            terms: (item) => [
              ...item.path.map((token) => settingsCatalogueCopy(copy, token)),
              ...item.terms,
            ],
            normalize: normalizeSearchText,
          ))
            (
              id: item.id,
              title: settingsCatalogueCopy(copy, item.title),
              breadcrumbs: item.path
                  .map((token) => settingsCatalogueCopy(copy, token))
                  .toList(),
              icon: item.icon,
              isSuperuser: item == arkSettingsEntry || item == silent,
              onOpen: () => item.open(context, accountReady: accountReady),
            ),
        ],
      );
    },
  );
}
