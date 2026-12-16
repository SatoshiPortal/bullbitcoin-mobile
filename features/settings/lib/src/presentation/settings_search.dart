import 'package:primitives/primitives.dart';

import '../settings_menu.dart';

List<SettingsEntry> searchSettings(
  Iterable<SettingsEntry> items,
  String query,
) => rankTextSearch(
  items,
  query,
  title: (item) => item.title,
  terms: (item) => [...item.breadcrumbs, ...item.keywords],
  normalize: normalizeSearchText,
);
