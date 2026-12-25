import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/signers_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart';

class SignersLedgerFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SignersLedgerFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final operation = switch (entry.id) {
      'signers-ledger-import' => LedgerOperation.importWallet,
      'signers-ledger-sign' => LedgerOperation.signTransaction,
      'signers-ledger-verify' => LedgerOperation.verifyAddress,
      _ => throw StateError('Not a Ledger fixture: ${entry.id}'),
    };
    return AtlasNavigableFrame(
      entry: entry,
      builder: (context) {
        final variant = AtlasFixtureVariants.of(context, entry.id);
        final fixture = ledgerFixtures[variant];
        if (fixture == null) {
          throw StateError('Unknown Ledger variant: $variant');
        }
        void show(String value) =>
            AtlasFixtureVariants.select(context, entry.id, value);
        return LedgerActionPage(
          operation: operation,
          stage: fixture.stage,
          problem: fixture.problem,
          transport: LedgerTransport.androidBluetoothOrUsb,
          deviceName: fixture.stage == LedgerStage.connecting
              ? signerFixtureLedgerName
              : null,
          address:
              operation == LedgerOperation.verifyAddress &&
                  fixture.stage == LedgerStage.processing
              ? signerFixtureAddress
              : null,
          scriptType: fixture.scriptType,
          onScriptTypeSelected: (type) =>
              show(signerScriptTypeVariants[type] ?? 'initial'),
          onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
          onStart: () => show('scanning'),
          onRetry: () => show('initial'),
          // The atlas has no system Settings, so Manage Permissions only
          // simulates the user's return: it resets to the initial variant.
          onOpenSettings: () => show('initial'),
        );
      },
    );
  }
}
