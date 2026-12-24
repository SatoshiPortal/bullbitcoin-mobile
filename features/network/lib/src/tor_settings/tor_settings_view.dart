import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart' show TorSettingsPage;

import '../network_l10n.dart';
import 'public/tor_settings_panel.dart';

final class TorSettingsView extends StatelessWidget {
  const TorSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    return TorSettingsPage(
      title: context.loc.torSettingsTitle,
      panel: const TorSettingsPanel(),
      onBack: () => Navigator.maybePop(context),
    );
  }
}
