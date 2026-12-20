import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:bull_ui/pages.dart';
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
    copy: const (
      title: 'Silent Payments',
      serversTitle: 'Server settings',
      serversSubtitle: 'Blindbit and Electrum',
      minScanTitle: 'Minimum scan amount',
      autoScanTitle: 'Automatic scanning',
      scanTitle: 'Scan',
      headerValidationTitle: 'Header validation',
      clearTitle: 'Clear scan state',
      clearSubtitle: 'Keeps payments; rescan from a block you choose',
      consoleTitle: 'Notifications (debug)',
      deleteLabel: 'Delete Silent Payments wallet',
    ),
    minScanValue: '500 sats',
    autoScan: (
      subtitle: demo.silentAutoScan
          ? 'On, new blocks are scanned as they arrive'
          : 'Off, you start every scan',
      enabled: demo.silentAutoScan,
      onChanged: (value) => demo.silentAutoScan = value,
    ),
    headerValidation: (
      subtitle: spDemoHeaderStatus,
      tone: BullStatusTone.warning,
    ),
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
