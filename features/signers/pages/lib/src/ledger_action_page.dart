import 'package:bull_ui/bull_ui.dart';

import 'signer_action_layout.dart'
    show
        SignerActionControl,
        SignerActionCopy,
        SignerActionLayout,
        SignerActionStage,
        SignerActionStatus,
        SignerAddressCard,
        SignerWalletTypeData;

/// One Ledger operation (`i-hw-ledger`) on the shared signer layout.
class LedgerActionPage extends StatelessWidget {
  final SignerActionCopy copy;
  final SignerActionStatus? status;
  final String? notice;
  final SignerActionStage stage;
  final ({String label, String value})? address;
  final SignerWalletTypeData? walletType;
  final VoidCallback? onBack;
  final SignerActionControl? primary;
  final SignerActionControl? permissions;
  final SignerActionControl? help;

  const LedgerActionPage({
    super.key,
    required this.copy,
    required this.stage,
    this.status,
    this.notice,
    this.address,
    this.walletType,
    this.onBack,
    this.primary,
    this.permissions,
    this.help,
  });

  @override
  Widget build(BuildContext context) => SignerActionLayout(
    copy: copy,
    stage: stage,
    status: status,
    notice: notice,
    onBack: onBack,
    details: switch (address) {
      final address? => SignerAddressCard(
        label: address.label,
        value: address.value,
      ),
      null => null,
    },
    walletType: walletType,
    primary: primary,
    permissions: permissions,
    help: help,
  );
}
