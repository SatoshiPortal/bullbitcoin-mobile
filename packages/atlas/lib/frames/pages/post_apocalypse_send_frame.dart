import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

/// Post-Apocalypse send recipient and amount frame (`accounts-post-apocalypse-send`).
class PostApocalypseSendFrame extends StatelessWidget {
  const PostApocalypseSendFrame({required this.entry, super.key});
  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => SendPaymentView(
      title: 'Send',
      stepLabels: const ['Recipient', 'Amount', 'Confirm'],
      stepSemanticLabel: (i, l) => '${i + 1}: $l',
      recipientLabel: 'Recipient',
      recipient: BullPaymentDestinationInput(
        value: 'tb1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3q0sl5k7',
        onChanged: (_) {},
        hint: 'Paste a payment address',
        pasteLabel: 'Paste',
        scanLabel: 'Scan',
        clearLabel: 'Clear',
        onPaste: () {},
        onScan: () {},
        onClear: () {},
        validAddress: Text(
          'tb1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3q0sl5k7',
          style: context.bullType.body,
        ),
      ),
      amountLabel: 'Amount',
      amount: Text('250 000 sats', style: context.bullType.headline),
      balance: Text('Balance: 1 000 000 sats', style: context.bullType.label),
      fromLabel: 'From',
      wallet: Text('Post-Apocalypse', style: context.bullType.body),
      maxLabel: 'MAX',
      settingsLabel: 'Advanced settings · Fast · 5 sat/vB',
      continueLabel: 'Continue',
      onBack: () => AtlasLink.back(context),
      onSettings: () {},
      onMax: () {},
      onContinue: () {},
      recipientReady: true,
    ),
  );
}
