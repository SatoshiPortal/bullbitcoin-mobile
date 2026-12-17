import 'package:bull_ui/bull_ui.dart'
    show BullInfoCard, BullNotice, BullNoticeTone, BullThemeX;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Warns that the Blindbit server is behind the chain, so the last scan could
/// not see the newest blocks.
class SpBlindbitBehindCard extends StatelessWidget {
  const SpBlindbitBehindCard({
    required this.blocksBehind,
    this.fieldManual = false,
    super.key,
  });

  final int blocksBehind;
  final bool fieldManual;

  @override
  Widget build(BuildContext context) {
    final warning = context.silentLoc.silentBlindbitBehindWarning(blocksBehind);
    return fieldManual
        ? BullNotice(body: warning, tone: BullNoticeTone.warning)
        : BullInfoCard(
            description: warning,
            tagColor: context.bull.warning,
            bgColor: context.bull.warningContainer,
          );
  }
}
