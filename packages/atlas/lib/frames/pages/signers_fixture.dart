import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart'
    show SignerActionControl, SignerWalletTypeData;
import 'package:material_ui/material_ui.dart'
    show DropdownButton, DropdownMenuItem, Material, MaterialLocalizations;

enum SignerFixturePhase {
  initial('Initial'),
  scanning('Scanning'),
  connecting('Connecting'),
  processing('Processing'),
  password('Waiting for password'),
  pairing('Pairing code'),
  verifyAddress('Address verification'),
  success('Success'),
  error('Error');

  final String label;
  const SignerFixturePhase(this.label);
}

enum SignerFixtureAction {
  importWallet('Start Import'),
  sign('Start Signing'),
  verify('Verify Address');

  final String button;
  const SignerFixtureAction(this.button);
}

const signerFixtureAddress = 'bc1qfixtureaddressonly';

/// The selector changes observations, not the hardware flow. The connect
/// action on the initial page is deliberately unavailable.
class SignerFixture extends StatefulWidget {
  final List<SignerFixturePhase> phases;
  final List<({String value, String title, String subtitle})> walletTypes;
  final Widget Function(BuildContext context, SignerFixtureState fixture)
  builder;

  const SignerFixture({
    super.key,
    required this.phases,
    required this.walletTypes,
    required this.builder,
  });

  @override
  State<SignerFixture> createState() => SignerFixtureState();
}

class SignerFixtureState extends State<SignerFixture> {
  SignerFixturePhase _phase = SignerFixturePhase.initial;
  int _walletType = 0;

  SignerFixturePhase get phase => _phase;
  bool get initial => _phase == SignerFixturePhase.initial;
  bool get error => _phase == SignerFixturePhase.error;

  SignerActionControl? primary(SignerFixtureAction action) => switch (_phase) {
    SignerFixturePhase.initial => (label: action.button, onPressed: null),
    SignerFixturePhase.error => (
      label: 'Try Again',
      onPressed: () => setState(() => _phase = SignerFixturePhase.initial),
    ),
    _ => null,
  };

  SignerWalletTypeData get walletType => (
    label: 'Select Wallet Type',
    selected: widget.walletTypes[_walletType].value,
    options: widget.walletTypes,
    onSelected: (value) {
      final index = widget.walletTypes.indexWhere(
        (item) => item.value == value,
      );
      if (index >= 0) setState(() => _walletType = index);
    },
  );

  SignerActionControl? help({
    required String title,
    required String subtitle,
    required List<String> instructions,
  }) => initial || error
      ? (
          label: 'Need Help?',
          onPressed: () => BullInstructionsSheet.show(
            context,
            title: title,
            subtitle: subtitle,
            closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            instructions: instructions,
          ),
        )
      : null;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: widget.builder(context, this)),
      Material(
        color: context.bull.surface,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const BullText('Atlas fixture:'),
              const Gap(8),
              Expanded(
                child: DropdownButton<SignerFixturePhase>(
                  isExpanded: true,
                  value: _phase,
                  items: [
                    for (final phase in widget.phases)
                      DropdownMenuItem(value: phase, child: Text(phase.label)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _phase = value);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

const signerWalletTypes = [
  (
    value: 'bip84',
    title: 'Segwit (BIP84)',
    subtitle: 'Native SegWit - Recommended',
  ),
  (
    value: 'bip49',
    title: 'Nested Segwit (BIP49)',
    subtitle: 'P2WPKH-nested-in-P2SH',
  ),
];
