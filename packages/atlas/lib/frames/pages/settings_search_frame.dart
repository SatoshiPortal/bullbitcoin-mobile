import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/settings_catalogue_fixture.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

class SettingsSearchFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsSearchFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SettingsSearchPage(
      hint: 'Search settings',
      startTyping: 'Start typing to see results.',
      noResults: 'No settings found.',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      search: (query) => [
        for (final item in rankTextSearch(
          settingsCatalogue,
          query,
          title: (item) => item.title,
          terms: (item) => item.terms,
          normalize: _normalizeEnglish,
        ))
          (
            id: item.id,
            title: item.title,
            breadcrumbs: item.path,
            icon: item.icon,
            isSuperuser: false,
            onOpen: () => item.open(context),
          ),
      ],
    ),
  );
}

String _normalizeEnglish(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[\u2018\u2019\u02bc\u00b4`]'), "'")
    .replaceAll(RegExp(r'[_\-–—]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
