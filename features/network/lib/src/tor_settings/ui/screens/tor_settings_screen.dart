import '../../../network_l10n.dart';
import '../../public/tor_settings_panel.dart';

import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class TorSettingsScreen extends StatelessWidget {
  const TorSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TorSettingsPage(
      title: context.loc.torSettingsTitle,
      panel: const TorSettingsPanel(),
    );
  }
}
