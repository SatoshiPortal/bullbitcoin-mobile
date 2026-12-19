import '../exchange_l10n.dart';
import '../exchange_landing_navigation.dart';

import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBadge, BullNotice, BullNoticeTone, BullThemeX;
import 'package:go_router/go_router.dart';

class ExchangeHomeKycCard extends StatelessWidget {
  const ExchangeHomeKycCard({
    required this.isKycLight,
    required this.isKycLimited,
    super.key,
  });

  final bool isKycLight;
  final bool isKycLimited;

  @override
  Widget build(BuildContext context) {
    final level = isKycLight
        ? context.loc.exchangeKycLevelLight
        : isKycLimited
        ? context.loc.exchangeKycLevelLimited
        : null;
    // Prototype `ex-dash` `.notice`: the ink block, opening verification.
    return BullNotice(
      tone: BullNoticeTone.ink,
      icon: Icons.person_outline,
      title: context.loc.exchangeKycCardTitle,
      body: context.loc.exchangeKycCardSubtitle,
      detail: level == null
          ? null
          : BullBadge(
              label: level,
              uppercase: true,
              background: Colors.transparent,
              foreground: context.bull.background,
              radius: 0,
              border: Border.all(
                color: context.bull.background.withValues(alpha: .4),
              ),
            ),
      onTap: () => context.pushNamed(BullExchangeNavigation.kycName),
      actionHint: context.loc.exchangeHomeOpen,
    );
  }
}
