import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';

/// Wallet-page notice shown while apocalypse mode blocks sending (and
/// optionally receiving).
class SendingOffNotice extends StatelessWidget {
  final VoidCallback? onMigrate;
  final bool sendingOff;
  final bool receivingOff;

  const SendingOffNotice({
    super.key,
    this.onMigrate,
    this.sendingOff = true,
    this.receivingOff = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!sendingOff && !receivingOff) return const SizedBox.shrink();
    final loc = ApocalypseLocalizations.of(context);
    final colors = context.bull;
    final bodyStyle = context.bullType.body.copyWith(color: colors.onSurface);
    final migrate = onMigrate;
    final (lead, body) = switch ((sendingOff, receivingOff)) {
      (true, true) => (
        loc.apocalypseSendingAndReceivingOffNoticeLead,
        loc.apocalypseSendingAndReceivingOffNoticeBody,
      ),
      (true, false) => (
        loc.apocalypseSendingOffNoticeLead,
        loc.apocalypseSendingOffNoticeBody,
      ),
      _ => (
        loc.apocalypseReceivingOffNoticeLead,
        loc.apocalypseReceivingOffNoticeBody,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.warning_amber_rounded,
              color: colors.onSurface,
              size: 24,
            ),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  TextSpan(
                    style: bodyStyle,
                    children: [
                      TextSpan(
                        text: lead,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(text: ' $body'),
                      if (migrate != null)
                        TextSpan(
                          text: ' ${loc.apocalypseSendingOffNoticeMigrateBody}',
                        ),
                    ],
                  ),
                ),
                if (migrate != null) ...[
                  const Gap(12),
                  BullButton.primary(
                    label: loc.apocalypseWarningMigrateButton,
                    onPressed: migrate,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
