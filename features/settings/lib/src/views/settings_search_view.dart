import 'package:settings_pages/settings_pages.dart' show SettingsSearchPage;
import 'package:material_ui/material_ui.dart';

import '../presentation/settings_search.dart';
import '../settings_menu.dart';

class SettingsSearchView extends StatelessWidget {
  final List<SettingsEntry> items;
  final SettingsLabels labels;

  const SettingsSearchView({
    super.key,
    required this.items,
    required this.labels,
  });

  @override
  Widget build(BuildContext context) => SettingsSearchPage(
    title: labels.title,
    onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
        ? () => Navigator.maybePop(context)
        : null,
    hint: labels.searchHint,
    startTyping: labels.searchStartTyping,
    noResults: labels.searchNoResults,
    search: (query) => [
      for (final entry in searchSettings(items, query))
        (
          id: entry.id,
          title: entry.title,
          breadcrumbs: entry.breadcrumbs,
          icon: entry.icon,
          isSuperuser: entry.isSuperuser,
          onOpen: () => entry.open(context),
        ),
    ],
  );
}
