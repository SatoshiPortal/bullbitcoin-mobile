import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_quick_actions_frame.dart';
import 'package:material_ui/material_ui.dart';

class SettingsExchangeQuickActionsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsExchangeQuickActionsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const SettingsQuickActionsFixture(exchange: true),
  );
}
