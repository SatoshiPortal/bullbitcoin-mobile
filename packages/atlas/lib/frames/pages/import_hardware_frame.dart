import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullInstructionsSheet;
import 'package:material_ui/material_ui.dart';

class ImportHardwareFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportHardwareFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => _ImportHardwareFixture(id: entry.id),
  );
}

class _ImportHardwareFixture extends StatelessWidget {
  final String id;

  const _ImportHardwareFixture({required this.id});

  @override
  Widget build(BuildContext context) {
    final device = _devices[id];
    if (device == null) {
      throw ArgumentError.value(id, 'id', 'Unknown import device');
    }
    final (name, instructions) = device;
    final coldcard = id == 'import-coldcard-mk4' || id == 'import-coldcard-q';
    void instructionsSheet() => BullInstructionsSheet.show(
      context,
      title: '$name Instructions',
      instructions: instructions,
    );
    final ImportHardwareActionData camera = (
      label: 'Open the camera',
      icon: Icons.qr_code_scanner,
      onPressed: () => AtlasLink.open(context, 'import-watch-only-scan'),
    );
    return ImportHardwarePage(
      title: name,
      headline: 'Connect $name',
      description: coldcard
          ? 'Import the wallet descriptor from your $name'
          : 'Scan the QR code from your $name',
      warning: id == 'import-jade'
          ? 'Make sure your Jade is updated to the latest firmware'
          : null,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-hardware'),
      instructionsLabel: 'Instructions',
      onInstructions: instructionsSheet,
      primary: coldcard
          ? (
              label: 'Scan NFC',
              icon: null,
              onPressed: () => BullInstructionsSheet.show(
                context,
                title: 'Tap your $name to import wallet descriptor via NFC',
                instructions: const [
                  'NFC requires the mobile app and is not available in the atlas.',
                ],
              ),
            )
          : camera,
      secondary: id == 'import-coldcard-q' ? camera : null,
    );
  }

  // English copy from wallet_import, without any signer dependencies.
  static const _devices = {
    'import-coldcard-mk4': (
      'Coldcard Mk4',
      [
        'Login to your Coldcard Mk4 device',
        'Add a passphrase if you have one (optional)',
        'Select the "Advanced/Tools" menu',
        'Click "Export Wallet"',
        'Select "Descriptor" as export type',
        'Press "Enter" on first screen',
        'Press "Enter" on second screen',
        'Select your address type (use Segwit if unsure)',
        'Click the number 3 to start the Coldcard NFC',
        'Click "Scan NFC" button',
        'Put the phone NFC on top of the Coldcard NFC',
        "That's it!",
      ],
    ),
    'import-coldcard-q': (
      'Coldcard Q',
      [
        'Login to your Coldcard Q device',
        'Add a passphrase if you have one (optional)',
        'Select the "Advanced/Tools" menu',
        'Click "Export Wallet"',
        'Select "Descriptor" as export type',
        'Press "Enter" on first screen',
        'Press "Enter" on second screen',
        'Select your address type (use Segwit if unsure)',
        'For QR, click the QR code button on the Coldcard Q device. It will show you a QR code on the device',
        'For NFC, click the NFC button on the Coldcard Q',
        'Click the "Open the camera" / "Scan NFC" button',
        'Scan the QR code you see on your ColdCard Q or put the phone NFC on top of the Coldcard NFC',
        "That's it!",
      ],
    ),
    'import-jade': (
      'Blockstream Jade',
      [
        'Turn on your Jade device',
        'Select "QR Mode" from the main menu',
        'Follow the device instructions to unlock the Jade',
        'Select "Options" from the main menu',
        'Select "Wallet" from the options list',
        'Select "Export Xpub" from the wallet menu',
        'If needed, select "Options" to change the address type',
        'On your mobile, click "open camera"',
        'Scan the QR code you see on your Jade.',
        "That's it!",
      ],
    ),
    'import-keystone': (
      'Keystone',
      [
        'Power on your Keystone',
        'Unlock it by entering your PIN',
        'Tap the "…" (three dots) in the top-right corner',
        'Tap "Connect Software Wallet"',
        'Select "BULL" from the list of wallets',
        'On your mobile, click "open camera"',
        'Scan the QR code displayed on your Keystone',
        'In the BULL wallet, choose your preferred derivation type. If you are not sure, select "Segwit (BIP84)"',
        'Enter a label for your Keystone wallet and tap "Import"',
        'Your Keystone is now connected and ready to use with BULL Wallet.',
      ],
    ),
    'import-krux': (
      'Krux',
      [
        'Turn on your Krux device',
        'Click Extended Public Key',
        'Click XPUB - QR Code',
        'On your mobile, click "open camera"',
        'Scan the QR code you see on your Krux.',
        "That's it!",
      ],
    ),
    'import-passport': (
      'Foundation Passport',
      [
        'Power on your Passport device',
        'Enter your PIN',
        'Select "Manage Account"',
        'Select "Connect Wallet"',
        'Select "Sparrow" option',
        'Select "Single-sig"',
        'Select "QR Code"',
        'On your mobile, click "open camera"',
        'Scan the QR code displayed on your Passport',
      ],
    ),
    'import-seedsigner': (
      'SeedSigner',
      [
        'Power on your SeedSigner device',
        'Open the "Seeds" menu',
        'Scan a SeedQR or enter your 12- or 24-word seed phrase',
        'Select "Export Xpub"',
        'Choose "Single Sig", then select your preferred script type (choose Native Segwit if unsure).',
        'Select "Animated" as the export option. On older SeedSigner firmware, select "Sparrow".',
        'On your mobile, click "open camera"',
        'Scan the QR code displayed on your SeedSigner',
        'Enter a label for your SeedSigner wallet and tap Import',
        'Setup complete',
      ],
    ),
    'import-specter': (
      'Specter',
      [
        'Power on your Specter device',
        'Enter your PIN',
        'Enter your seed/key (chose which ever option suits you)',
        'Follow the prompts according to your chosen method',
        'Select "Master public keys"',
        'Choose "Single key"',
        'Disable "Use SLIP-132"',
        'On your mobile, click "open camera"',
        'Scan the QR code displayed on your Specter',
        'Enter a label for your Specter wallet and tap Import',
        'Setup is complete',
      ],
    ),
  };
}
