import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, Widget;
import 'package:overview_pages/overview_pages.dart' show WalletPaymentActions;
import 'package:primitives/primitives.dart' show ScriptType;
import 'package:sync/sync.dart' show WalletKey;

typedef OverviewReceiveTarget = ({
  WalletKey key,
  ScriptType scriptType,
  bool signsLocally,
});

/// Home starts the default flows without a selected wallet.
class OverviewWalletButtons extends StatelessWidget {
  final String receiveLabel;
  final String sendLabel;
  final void Function(OverviewReceiveTarget?) onReceive;
  final void Function(WalletKey?) onSend;

  const OverviewWalletButtons.home({
    super.key,
    required this.receiveLabel,
    required this.sendLabel,
    required this.onReceive,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) => WalletPaymentActions(
    receiveLabel: receiveLabel,
    sendLabel: sendLabel,
    onReceive: () {
      if (context.mounted) onReceive(null);
    },
    onSend: () {
      if (context.mounted) onSend(null);
    },
  );
}
