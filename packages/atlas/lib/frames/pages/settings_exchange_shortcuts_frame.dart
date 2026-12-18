import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_shortcuts_frame.dart';
import 'package:material_ui/material_ui.dart';

class SettingsExchangeShortcutsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsExchangeShortcutsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const SettingsShortcutsFixture(exchange: true),
  );
}
