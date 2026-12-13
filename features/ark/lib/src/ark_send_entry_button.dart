import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show ValueListenableBuilder;
import 'package:get_it/get_it.dart';

import 'ark_foreground_host.dart';
import 'presentation/ark_l10n.dart';

/// Published presentation for an explicit Ark source choice in another flow.
class ArkSendEntryButton extends StatelessWidget {
  final ArkAccountId account;
  final VoidCallback onPressed;
  final ValueListenable<bool>? sendingOff;
  const ArkSendEntryButton({
    super.key,
    required this.account,
    required this.onPressed,
    this.sendingOff,
  });

  @override
  Widget build(BuildContext context) {
    final off =
        sendingOff ??
        (GetIt.instance.isRegistered<ArkForegroundHost>()
            ? GetIt.instance<ArkForegroundHost>().sendingOff
            : null);
    if (off == null) return _button(context);
    return ValueListenableBuilder<bool>(
      valueListenable: off,
      builder: (context, hidden, _) =>
          hidden ? const SizedBox.shrink() : _button(context),
    );
  }

  Widget _button(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(account.serverIdentity, style: null),
          BullButton.big(
            label: l10n.sendFromArkAccount(account.parent.hex),
            onPressed: onPressed,
            bgColor: context.bull.primary,
            textColor: context.bull.onPrimary,
          ),
        ],
      ),
    );
  }
}
