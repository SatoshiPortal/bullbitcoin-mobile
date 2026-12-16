import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

final class ExchangeDashboardVerificationCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<String> levels;
  final VoidCallback onTap;

  const ExchangeDashboardVerificationCard({
    required this.title,
    required this.subtitle,
    required this.levels,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      tileColor: colors.secondaryFixed,
      leading: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.person_outline_outlined,
            color: colors.surfaceFixed,
            size: 32,
          ),
          const Gap(2),
          for (final level in levels)
            Text(
              level,
              style: context.bullType.label.copyWith(
                color: colors.surfaceFixed,
              ),
            ),
        ],
      ),
      title: Text(
        title,
        style: context.bullType.body.copyWith(
          color: colors.onPrimary,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: context.bullType.body.copyWith(
          color: colors.onPrimaryFixed,
          fontWeight: FontWeight.w500,
        ),
      ),
      titleAlignment: ListTileTitleAlignment.center,
      onTap: onTap,
      trailing: Icon(Icons.arrow_forward, color: colors.surfaceFixed, size: 24),
    );
  }
}

/// A DCA or Auto-Buy control on the Exchange dashboard.
class ExchangeDashboardToggleTile extends StatelessWidget {
  final String label;
  final Widget control;
  final Widget? titleDetails;
  final Widget? subtitle;
  final bool _labelOnControl;

  ExchangeDashboardToggleTile({
    super.key,
    required this.label,
    required bool value,
    required ValueChanged<bool>? onChanged,
    this.titleDetails,
    this.subtitle,
  }) : _labelOnControl = true,
       control = MergeSemantics(
         child: Semantics(
           label: label,
           child: BullSwitch(value: value, onChanged: onChanged),
         ),
       );

  const ExchangeDashboardToggleTile.withControl({
    super.key,
    required this.label,
    required this.control,
    this.subtitle,
  }) : titleDetails = null,
       _labelOnControl = false;

  @override
  Widget build(BuildContext context) {
    final name = ExcludeSemantics(
      excluding: _labelOnControl,
      child: Text(label),
    );
    final details = titleDetails;
    return ListTile(
      title: Row(
        children: [
          Expanded(
            child: details == null
                ? name
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [name, details],
                  ),
          ),
          control,
        ],
      ),
      subtitle: subtitle,
    );
  }
}

/// The limit-orders container and its entry point when no orders are active.
class ExchangeLimitOrdersCard extends StatelessWidget {
  final Widget _content;

  ExchangeLimitOrdersCard({super.key, required Widget content})
    : _content = Padding(
        key: content.key,
        padding: const EdgeInsets.all(BullSpacing.md),
        child: content,
      );

  ExchangeLimitOrdersCard.empty({
    super.key,
    required String title,
    required VoidCallback onCreate,
  }) : _content = _EmptyLimitOrdersRow(
         key: const ValueKey('inactive'),
         title: title,
         onCreate: onCreate,
       );

  @override
  Widget build(BuildContext context) => BullBorderedTile(
    padding: EdgeInsets.zero,
    backgroundColor: context.bull.surface,
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: _content,
    ),
  );
}

class _EmptyLimitOrdersRow extends StatelessWidget {
  final String title;
  final VoidCallback onCreate;

  const _EmptyLimitOrdersRow({
    super.key,
    required this.title,
    required this.onCreate,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onCreate,
        // The padding enlarges the tap target without enlarging the ink.
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.md),
          child: InkWell(
            excludeFromSemantics: true,
            onTap: onCreate,
            child: Row(
              children: [
                const Icon(Icons.multiline_chart),
                const Gap(BullSpacing.sm),
                Expanded(
                  child: BullText(
                    title,
                    role: BullTextRole.body,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
