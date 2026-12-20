import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullConfirmDialog, BullStatusTone;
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
  final blindbit = SpDemoBackend('Blindbit URL', spDemoBlindbit);
  final electrum = SpDemoBackend('Electrum URL', spDemoElectrum);
  var minScan = 500;
  var consoleLines = const [
    '10:08:02  ScanStarted ${spDemoLastScanned + 1} -> $spDemoTip',
  ];
  return StatefulBuilder(
    builder: (context, setState) {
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
        minScanValue: '$minScan sats',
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
        onServers: () => _openServers(context, blindbit, electrum),
        onMinScan: () => BullBottomSheet.show<void>(
          context: context,
          avoidKeyboard: true,
          child: SpMinScanAmountSheet(
            title: 'Minimum scan amount',
            initialAmount: minScan,
            unitLabel: 'sats',
            notes: const [
              'Lower amounts include smaller payments but can slow scanning. A higher minimum may miss payments below it.',
              'To look for earlier payments at a lower minimum, clear scan state and scan from before those payments.',
            ],
            saveLabel: 'Save',
            isValid: (amount) => amount >= 0,
            onSave: (amount) {
              setState(() => minScan = amount);
              Navigator.of(context).pop();
            },
          ),
        ),
        onScan: () => AtlasLink.open(context, 'tools-sp-scan'),
        onHeaderValidation: () =>
            AtlasLink.open(context, 'tools-sp-header-validation'),
        // The Atlas keeps its demo wallet: confirming changes nothing.
        onClear: () => BullConfirmDialog.show(
          context,
          title: 'Clear scan state?',
          message: 'This keeps your wallet data, payments, and settings. The next scan will start from a height you choose.',
          confirmLabel: 'Clear',
          cancelLabel: 'Cancel',
        ),
        onConsole: () => BullBottomSheet.show<void>(
          context: context,
          child: StatefulBuilder(
            builder: (context, setSheetState) => SpNotificationsSheet(
              title: 'Notifications (debug)',
              emptyLabel: 'No notifications yet.',
              clearLabel: 'Clear',
              lines: consoleLines,
              onClear: consoleLines.isEmpty
                  ? null
                  : () => setSheetState(() => consoleLines = const []),
            ),
          ),
        ),
        onDelete: () => BullConfirmDialog.show(
          context,
          title: 'Delete Silent Payments wallet?',
          message: 'This removes the local Silent Payments wallet and revokes its secret.',
          confirmLabel: 'Delete',
          cancelLabel: 'Cancel',
          destructive: true,
        ),
        isBusy: false,
      );
    },
  );
}

Future<void> _openServers(
  BuildContext context,
  SpDemoBackend blindbit,
  SpDemoBackend electrum,
) => BullBottomSheet.show<void>(
  context: context,
  avoidKeyboard: true,
  child: StatefulBuilder(
    builder: (sheetContext, setState) => SpServerSheet(
      title: 'Server settings',
      child: SpBackendFormSection(
        networkField: const SpSettingsNetwork(
          network: 'mainnet',
          label: 'Network',
          helperText: 'Network is fixed after wallet creation',
        ),
        blindbit: blindbit.field(setState),
        electrum: electrum.field(setState),
        testLabel: 'Test',
        isBusy: false,
        submit: SpBackendSubmit(
          label: 'Save',
          onPressed: blindbit.connected && electrum.connected
              ? () => Navigator.of(sheetContext).pop()
              : null,
        ),
      ),
    ),
  ),
);
