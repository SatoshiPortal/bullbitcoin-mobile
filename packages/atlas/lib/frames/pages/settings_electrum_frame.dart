import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_server_fixture.dart';
import 'package:material_ui/material_ui.dart';

class SettingsElectrumFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsElectrumFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const SettingsServerFixture(electrum: true),
  );
}
