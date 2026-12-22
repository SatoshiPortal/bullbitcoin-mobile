import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/signers_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

class SignersShowPsbtFrame extends StatelessWidget {
  const SignersShowPsbtFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final fixture = showPsbtFixtures[variant];
      if (fixture == null) {
        throw StateError('Unknown PSBT handoff variant: $variant');
      }
      void back() => AtlasLink.back(context, fallbackEntryId: 'home-wallet');
      return ShowPsbtPage(
        onBack: back,
        onDone: back,
        qrBuilder: fixture.qr
            ? (context, semanticsLabel) => Column(
                children: [
                  BullQrCode(
                    data: signerFixtureQrData,
                    size: 300,
                    semanticsLabel: semanticsLabel,
                  ),
                  const Gap(16),
                ],
              )
            : null,
        // The NFC write and the device instructions are not framed.
        onNfc: fixture.nfc
            ? () => AtlasLink.follow(
                context,
                AtlasNavigationAction.writeSignerNfc,
              )
            : null,
        onInstructions: fixture.instructions
            ? () => AtlasLink.follow(
                context,
                AtlasNavigationAction.showSignerInstructions,
              )
            : null,
      );
    },
  );
}
