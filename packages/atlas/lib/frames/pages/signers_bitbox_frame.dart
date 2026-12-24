import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/signers_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart'
    show BitBoxActionPage, SignerActionCopy, SignerActionStage;

class SignersBitBoxFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SignersBitBoxFrame({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final action = switch (entry.id) {
      'signers-bitbox-import' => SignerFixtureAction.importWallet,
      'signers-bitbox-sign' => SignerFixtureAction.sign,
      'signers-bitbox-verify' => SignerFixtureAction.verify,
      _ => throw StateError('Not a BitBox fixture: ${entry.id}'),
    };
    return AtlasNavigableFrame(
      entry: entry,
      builder: (_) => SignerFixture(
        phases: [
          SignerFixturePhase.initial,
          SignerFixturePhase.scanning,
          SignerFixturePhase.connecting,
          SignerFixturePhase.processing,
          SignerFixturePhase.password,
          SignerFixturePhase.pairing,
          if (action == SignerFixtureAction.verify)
            SignerFixturePhase.verifyAddress,
          SignerFixturePhase.success,
          SignerFixturePhase.error,
        ],
        walletTypes: signerWalletTypes,
        builder: (_, fixture) => _page(action, fixture),
      ),
    );
  }

  Widget _page(SignerFixtureAction action, SignerFixtureState fixture) {
    final title = switch (action) {
      SignerFixtureAction.importWallet => 'Import BitBox Wallet',
      SignerFixtureAction.sign => 'Sign Transaction',
      SignerFixtureAction.verify => 'Verify Address on BitBox',
    };
    final (headline, detail) = switch (fixture.phase) {
      SignerFixturePhase.initial => (
        'Connect Your BitBox Device',
        'Make sure your BitBox is unlocked and connected via USB.',
      ),
      SignerFixturePhase.scanning => (
        'Scanning for Devices',
        'Looking for your BitBox device…',
      ),
      SignerFixturePhase.connecting => (
        'Connecting to BitBox',
        'Establishing secure connection…',
      ),
      SignerFixturePhase.processing => switch (action) {
        SignerFixtureAction.importWallet => (
          'Importing Wallet',
          'Setting up your watch-only wallet…',
        ),
        SignerFixtureAction.sign => (
          'Signing Transaction',
          'Please confirm the transaction on your BitBox device…',
        ),
        SignerFixtureAction.verify => (
          'Showing address on BitBox…',
          'Please confirm the address on your BitBox device.',
        ),
      },
      SignerFixturePhase.password => (
        'Enter Password',
        'Please enter your password on the BitBox device to continue.',
      ),
      SignerFixturePhase.pairing => (
        'Pairing Code',
        'Verify this code matches your BitBox screen, then confirm on the device.',
      ),
      SignerFixturePhase.verifyAddress => (
        'Verify Address',
        'Compare this address with your BitBox screen',
      ),
      SignerFixturePhase.success => switch (action) {
        SignerFixtureAction.importWallet => (
          'Wallet Imported Successfully',
          'Your BitBox wallet has been imported successfully.',
        ),
        SignerFixtureAction.sign => (
          'Transaction Signed Successfully',
          'Your transaction has been signed successfully.',
        ),
        SignerFixtureAction.verify => (
          'Address Verified Successfully',
          'The address has been verified on your BitBox device.',
        ),
      },
      SignerFixturePhase.error => (
        '$title Failed',
        'No BitBox devices found. Make sure your device is powered on and connected via USB.',
      ),
    };
    return BitBoxActionPage(
      copy: SignerActionCopy(
        title: title,
        headline: 'Connect Your BitBox Device',
        detail: 'Make sure your BitBox is unlocked and connected via USB.',
      ),
      status: fixture.initial ? null : (title: headline, detail: detail),
      stage: switch (fixture.phase) {
        SignerFixturePhase.initial => SignerActionStage.idle,
        SignerFixturePhase.success => SignerActionStage.success,
        SignerFixturePhase.error => SignerActionStage.failure,
        _ => SignerActionStage.busy,
      },
      address: fixture.phase == SignerFixturePhase.verifyAddress
          ? (
              label: 'Address to verify:',
              value: signerFixtureAddress,
              instruction: 'Please verify this address on your BitBox device',
            )
          : null,
      pairingCode: fixture.phase == SignerFixturePhase.pairing
          ? (
              value: 'DEMO 0000',
              instruction: 'Waiting for confirmation on BitBox…',
            )
          : null,
      walletType: action == SignerFixtureAction.importWallet && fixture.initial
          ? fixture.walletType
          : null,
      primary: fixture.primary(action),
      help: fixture.help(
        title: 'BitBox Troubleshooting',
        subtitle: 'First, make sure your BitBox device is connected to your phone USB port. If your device still doesn’t connect with the app, try the following:',
        instructions: const [
          'Make sure you have the latest firmware installed on your BitBox.',
          'Make sure your phone has USB permissions enabled.',
          'Restart your BitBox device by unplugging and reconnecting it.',
        ],
      ),
    );
  }
}
