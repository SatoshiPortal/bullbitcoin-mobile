import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:silent_pages/silent_pages.dart'
    show SpHeaderValidationDisplay, SpSettingsPage;
import 'package:material_ui/material_ui.dart';

class SpSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SpSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) =>
      AtlasNavigableFrame(entry: entry, builder: _settings);
}

Widget _settings(BuildContext context) {
  final demo = AtlasWalletScope.of(context);
  return SpSettingsPage(
    minScanAmountSat: 500,
    autoScanEnabled: demo.silentAutoScan,
    onAutoScanChanged: (value) => demo.silentAutoScan = value,
    headerValidationStatus: SpHeaderValidationDisplay.syncingHeaders,
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    // The app's view opens these sheets and dialogs; a frame only mounts the
    // page, so the rows stay enabled and lead nowhere here.
    onServers: () {},
    onMinScan: () {},
    onClear: () {},
    onConsole: () {},
    onDelete: () {},
    onScan: () => AtlasLink.open(context, 'tools-sp-scan'),
    onHeaderValidation: () =>
        AtlasLink.open(context, 'tools-sp-header-validation'),
    isBusy: false,
  );
}
