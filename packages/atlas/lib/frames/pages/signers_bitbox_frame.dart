import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/signers_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart';

class SignersBitBoxFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SignersBitBoxFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final operation = switch (entry.id) {
      'signers-bitbox-import' => BitBoxOperation.importWallet,
      'signers-bitbox-sign' => BitBoxOperation.signTransaction,
      'signers-bitbox-verify' => BitBoxOperation.verifyAddress,
      _ => throw StateError('Not a BitBox fixture: ${entry.id}'),
    };
    return AtlasNavigableFrame(
      entry: entry,
      builder: (context) {
        final variant = AtlasFixtureVariants.of(context, entry.id);
        final fixture = bitBoxFixtures[variant];
        if (fixture == null) {
          throw StateError('Unknown BitBox variant: $variant');
        }
        void show(String value) =>
            AtlasFixtureVariants.select(context, entry.id, value);
        return BitBoxActionPage(
          operation: operation,
          stage: fixture.stage,
          problem: fixture.problem,
          bluetooth: false,
          address: fixture.stage == BitBoxStage.addressVerification
              ? signerFixtureAddress
              : null,
          pairingCode: fixture.stage == BitBoxStage.pairingCode
              ? signerFixturePairingCode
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
