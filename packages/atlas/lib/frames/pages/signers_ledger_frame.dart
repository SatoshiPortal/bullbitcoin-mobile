import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/signers_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Icons;

class SignersLedgerFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SignersLedgerFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final action = switch (entry.id) {
      'signers-ledger-import' => SignerFixtureAction.importWallet,
      'signers-ledger-sign' => SignerFixtureAction.sign,
      'signers-ledger-verify' => SignerFixtureAction.verify,
      _ => throw StateError('Not a Ledger fixture: ${entry.id}'),
    };
    return AtlasNavigableFrame(
      entry: entry,
      builder: (_) => SignerFixture(
        phases: const [
          SignerFixturePhase.initial,
          SignerFixturePhase.scanning,
          SignerFixturePhase.connecting,
          SignerFixturePhase.processing,
          SignerFixturePhase.success,
          SignerFixturePhase.error,
        ],
        walletTypes: const [
          ...signerWalletTypes,
          BullSelectableListItem(
            value: 'bip44',
            title: 'Legacy (BIP44)',
            subtitle1: 'P2PKH - Older format',
            subtitle2: '',
          ),
        ],
        builder: (_, fixture) => _page(action, fixture),
      ),
    );
  }

  Widget _page(SignerFixtureAction action, SignerFixtureState fixture) {
    final title = switch (action) {
      SignerFixtureAction.importWallet => 'Import Ledger Wallet',
      SignerFixtureAction.sign => 'Sign Transaction',
      SignerFixtureAction.verify => 'Verify Address on Ledger',
    };
    final (headline, detail, icon) = switch (fixture.phase) {
      SignerFixturePhase.initial => (
        'Connect Your Ledger Device',
        'Make sure your Ledger is unlocked with the Bitcoin app opened and Bluetooth enabled.',
        Icons.bluetooth,
      ),
      SignerFixturePhase.scanning => (
        'Scanning for Devices',
        'Looking for Ledger devices nearby…',
        Icons.bluetooth_searching,
      ),
      SignerFixturePhase.connecting => (
        'Connecting to Nano X',
        'Establishing secure connection…',
        Icons.bluetooth_searching,
      ),
      SignerFixturePhase.processing => switch (action) {
        SignerFixtureAction.importWallet => (
          'Importing Wallet',
          'Setting up your watch-only wallet…',
          Icons.download,
        ),
        SignerFixtureAction.sign => (
          'Signing Transaction',
          'Please confirm the transaction on your Ledger device…',
          Icons.edit,
        ),
        SignerFixtureAction.verify => (
          'Showing address on Ledger…',
          'Please confirm the address on your Ledger device.',
          Icons.verified_user,
        ),
      },
      SignerFixturePhase.success => switch (action) {
        SignerFixtureAction.importWallet => (
          'Wallet Imported Successfully',
          'Your Ledger wallet has been imported successfully.',
          Icons.check_circle,
        ),
        SignerFixtureAction.sign => (
          'Transaction Signed Successfully',
          'Your transaction has been signed successfully.',
          Icons.check_circle,
        ),
        SignerFixtureAction.verify => (
          'Verifying address on Ledger…',
          'The address has been verified on your Ledger device.',
          Icons.check_circle,
        ),
      },
      SignerFixturePhase.error => (
        '$title Failed',
        'No Ledger devices found. Make sure your device is powered on and has Bluetooth enabled.',
        Icons.error,
      ),
      _ => throw StateError('Not a Ledger phase: ${fixture.phase}'),
    };
    return LedgerActionPage(
      copy: SignerActionCopy(title: title, headline: headline, detail: detail),
      icon: icon,
      initial: fixture.initial,
      discovering:
          fixture.phase == SignerFixturePhase.scanning ||
          fixture.phase == SignerFixturePhase.connecting,
      address:
          action == SignerFixtureAction.verify &&
              fixture.phase == SignerFixturePhase.processing
          ? (label: 'Address to verify:', value: signerFixtureAddress)
          : null,
      walletType: action == SignerFixtureAction.importWallet && fixture.initial
          ? fixture.walletType
          : null,
      primary: fixture.primary(action),
      help: fixture.help(
        title: 'Ledger Troubleshooting',
        subtitle: 'First, make sure your Ledger device is unlocked and the Bitcoin app is opened. If your device still doesn’t connect with the app, try the following:',
        instructions: const [
          'Restart your Ledger device.',
          'Make sure your phone has Bluetooth turned on and permitted.',
          'Make sure your Ledger has Bluetooth turned on.',
          'Make sure you have installed the latest version of the Bitcoin app from Ledger Live.',
          'Make sure your Ledger device is using the latest firmware, you can update the firmware using the Ledger Live desktop app.',
        ],
      ),
    );
  }
}
