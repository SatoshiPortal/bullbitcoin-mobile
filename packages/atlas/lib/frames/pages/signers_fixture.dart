import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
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
  final List<BullSelectableListItem> walletTypes;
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

  SignerWalletType get walletType => (
    label: 'Wallet Type:',
    value: widget.walletTypes[_walletType].title,
    onPressed: _pickWalletType,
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

  Future<void> _pickWalletType() async {
    final selected = await BullBottomSheet.show<String>(
      context: context,
      child: SignerWalletTypeSheet(
        title: 'Select Wallet Type',
        selectedValue: widget.walletTypes[_walletType].value,
        items: widget.walletTypes,
        onSelected: Navigator.of(context).pop<String>,
      ),
    );
    if (!mounted || selected == null) return;
    final index = widget.walletTypes.indexWhere(
      (item) => item.value == selected,
    );
    if (index >= 0) setState(() => _walletType = index);
  }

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
  BullSelectableListItem(
    value: 'bip84',
    title: 'Segwit (BIP84)',
    subtitle1: 'Native SegWit - Recommended',
    subtitle2: '',
  ),
  BullSelectableListItem(
    value: 'bip49',
    title: 'Nested Segwit (BIP49)',
    subtitle1: 'P2WPKH-nested-in-P2SH',
    subtitle2: '',
  ),
];
