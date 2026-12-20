import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef SpCoinRowData = ({
  String amount,
  String subtitle,
  Widget badge,
  IconData statusIcon,
  Color statusColor,
  String statusLabel,
  VoidCallback? onTap,
  String? tapLabel,
});

class SpBadge extends StatelessWidget {
  final String label;
  final Color color;

  const SpBadge({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => BullBadge(
    label: label,
    background: color.withValues(alpha: 0.15),
    foreground: color,
    border: Border.all(color: color),
  );
}

class SpCoinsPage extends StatelessWidget {
  final String title;
  final String emptyLabel;
  final List<SpCoinRowData> coins;
  final VoidCallback? onBack;

  const SpCoinsPage({
    super.key,
    required this.title,
    required this.emptyLabel,
    required this.coins,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(title: title, onBack: onBack),
    ),
    body: SafeArea(
      child: coins.isEmpty
          ? Center(
              child: Text(
                emptyLabel,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(
                horizontal: BullSpacing.page,
                vertical: BullSpacing.sm,
              ),
              itemCount: coins.length,
              separatorBuilder: (context, _) => Divider(
                height: BullSizes.borderHairline,
                thickness: BullSizes.borderHairline,
                color: context.bull.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final coin = coins[index];
                return BullListRow(
                  leading: coin.badge,
                  title: coin.subtitle,
                  value: coin.amount,
                  showChevron: false,
                  onTap: coin.onTap,
                  tapLabel: coin.tapLabel,
                  trailing: Tooltip(
                    message: coin.statusLabel,
                    child: BullIcon(
                      coin.statusIcon,
                      size: 20,
                      color: coin.statusColor,
                    ),
                  ),
                );
              },
            ),
    ),
  );
}
