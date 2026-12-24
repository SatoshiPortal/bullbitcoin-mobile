import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart'
    show ShowPsbtData, ShowPsbtPage;

class SignersShowPsbtFrame extends StatelessWidget {
  const SignersShowPsbtFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      void back() => AtlasLink.back(context, fallbackEntryId: 'home-wallet');
      return ShowPsbtPage(
        data: const ShowPsbtData(
          title: 'Sign transaction',
          doneLabel: "I'm done",
          nfcLabel: 'Sign via NFC',
          instructionsLabel: 'Instructions',
        ),
        onBack: back,
        onDone: back,
        onNfc: () {},
        onInstructions: () {},
        qr: const Column(
          children: [
            // Deliberately not a transaction or something a signer could sign.
            BullQrCode(
              data: 'Atlas preview only',
              size: 300,
              semanticsLabel: 'QR code',
            ),
            Gap(16),
          ],
        ),
      );
    },
  );
}
