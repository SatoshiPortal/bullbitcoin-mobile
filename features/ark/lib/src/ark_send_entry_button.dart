import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

/// Published presentation for an explicit Ark source choice in another flow.
class ArkSendEntryButton extends StatelessWidget {
  final ArkAccountId account;
  final VoidCallback onPressed;
  const ArkSendEntryButton({
    super.key,
    required this.account,
    required this.onPressed,
  });
  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(account.serverIdentity, style: null),
          BullButton.primary(
            label: l10n.sendFromArkAccount(account.parent.hex),
            uppercase: true,
            onPressed: onPressed,
          ),
        ],
      ),
    );
  }
}
