import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef SpCoinRowData = ({
  String amount,
  String subtitle,
  Widget badge,
  IconData statusIcon,
  Color statusColor,
  String statusLabel,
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: onBack),
      title: Text(
        title,
        style: context.bullType.subtitle.copyWith(fontWeight: FontWeight.w500),
      ),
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
          : ListView.builder(
              itemCount: coins.length,
              itemBuilder: (context, index) {
                final coin = coins[index];
                return ListTile(
                  leading: coin.badge,
                  title: Text(coin.amount),
                  subtitle: Text(
                    coin.subtitle,
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.textMuted),
                  ),
                  trailing: Tooltip(
                    message: coin.statusLabel,
                    child: Icon(coin.statusIcon, color: coin.statusColor),
                  ),
                );
              },
            ),
    ),
  );
}
