import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/ui/receive_localizations.dart';
import 'package:signers/signers.dart';
import 'package:sync/sync.dart' show Keychain;

class VerifyAddressOnLedgerButton extends StatelessWidget {
  const VerifyAddressOnLedgerButton({super.key});
  @override
  Widget build(BuildContext context) => _ReceiveSummaryRow(
    leading: const BullIcon(BullIcons.verified),
    title: Text(context.loc.receiveVerifyAddressLedger),
    onTap: () {
      final state = context.read<ReceiveBloc>().state;
      final wallet = state.wallet;
      final address = state.bitcoinAddress;
      final path = wallet?.derivationPath;
      if (wallet == null || address == null || path == null) {
        BullSnackBar.show(
          context,
          message: context.loc.receiveVerifyAddressError,
        );
        return;
      }
      final chain = address.keyChain == Keychain.external ? '0' : '1';
      SignersNavigation.verifyLedger(
        context,
        network: wallet.network.env,
        address: state.address,
        derivationPath: '$path/$chain/${address.index}',
        requestedDeviceType: wallet.signerDevice,
        scriptType: wallet.scriptType,
      );
    },
  );
}

class VerifyAddressOnBitBoxButton extends StatelessWidget {
  const VerifyAddressOnBitBoxButton({super.key});
  @override
  Widget build(BuildContext context) => _ReceiveSummaryRow(
    leading: const BullIcon(BullIcons.verified),
    title: Text(context.loc.receiveVerifyBitbox),
    onTap: () {
      final state = context.read<ReceiveBloc>().state;
      final wallet = state.wallet;
      final address = state.bitcoinAddress;
      final path = wallet?.derivationPath;
      if (wallet == null || address == null || path == null) {
        BullSnackBar.show(
          context,
          message: context.loc.receiveVerifyAddressError,
        );
        return;
      }
      final chain = address.keyChain == Keychain.external ? '0' : '1';
      SignersNavigation.verifyBitBox(
        context,
        network: wallet.network.env,
        address: state.address,
        derivationPath: '$path/$chain/${address.index}',
        requestedDeviceType: wallet.signerDevice,
        scriptType: wallet.scriptType,
      );
    },
  );
}

/// Receive summary layout; actions retain their own 48 dp kit targets.
class _ReceiveSummaryRow extends StatelessWidget {
  const _ReceiveSummaryRow({required this.title, this.leading, this.onTap});
  final Widget title;
  final Widget? leading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.appColors.outline)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            if (leading case final icon?) ...[icon, const Gap(16)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
