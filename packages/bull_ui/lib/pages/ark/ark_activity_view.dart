import 'package:bull_ui/bull_ui.dart';

final class ArkActivityData {
  final List<ArkActivityGroupData> groups;

  const ArkActivityData({required this.groups});
}

final class ArkActivityCopy {
  final String empty;
  final String hint;
  final String badge;

  const ArkActivityCopy({
    required this.empty,
    required this.hint,
    required this.badge,
  });
}

class ArkActivityView extends StatelessWidget {
  final ArkActivityData data;
  final ArkActivityCopy copy;
  final ValueChanged<int> onOpen;

  const ArkActivityView({
    super.key,
    required this.data,
    required this.copy,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    if (data.groups.isEmpty) return _ArkActivityEmpty(copy.empty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in data.groups) ...[
          Semantics(
            header: true,
            child: BullText(
              group.label,
              role: BullTextRole.label,
              color: context.bull.onSurface,
            ),
          ),
          const Gap(BullSpacing.md),
          for (final movement in group.rows)
            ArkActivityTile(
              data: movement,
              hint: copy.hint,
              badge: copy.badge,
              onTap: () => onOpen(movement.index),
            ),
          const Gap(BullSpacing.md),
        ],
      ],
    );
  }
}

class _ArkActivityEmpty extends StatelessWidget {
  final String label;

  const _ArkActivityEmpty(this.label);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: BullText(
      label,
      role: BullTextRole.body,
      maxLines: 2,
      textAlign: TextAlign.center,
    ),
  );
}

/// One observed movement, styled like the app's transaction row. Tapping
/// opens its details, styled like the app's transaction details.
class ArkActivityTile extends StatelessWidget {
  final ArkActivityRowData data;
  final String hint;
  final String badge;
  final VoidCallback onTap;

  const ArkActivityTile({
    super.key,
    required this.data,
    required this.hint,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: Semantics(
        button: true,
        label: data.semantics,
        hint: hint,
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(BullSpacing.md),
            decoration: BoxDecoration(
              color: context.bull.surface,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(BullSpacing.xs),
                  decoration: BoxDecoration(
                    color: context.bull.surface,
                    border: Border.all(color: context.bull.border),
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.card,
                    ),
                  ),
                  child: BullIcon(data.icon, color: context.bull.onSurface),
                ),
                const Gap(BullSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BullText(
                        data.amount,
                        role: BullTextRole.body,
                        fontWeight: FontWeight.w500,
                      ),
                      // A plain payment needs no label: its direction shows.
                      if (data.kind case final kind?) ...[
                        const Gap(BullSpacing.xxs),
                        _KindChip(kind),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    BullBadge(
                      label: badge,
                      background: context.bull.bitcoinOrange,
                      foreground: context.bull.onSurface,
                      radius: context.bullShapes.badge,
                      textStyle: context.bullType.caption,
                      padding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.xxs,
                        vertical: 2,
                      ),
                    ),
                    const Gap(BullSpacing.xxs),
                    _status(context),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // As the app's rows: settled shows when with a check, pending says so.
  Widget _status(BuildContext context) {
    return switch (data.tone) {
      ArkActivityTone.settled => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BullText(
            data.status,
            role: BullTextRole.caption,
            color: context.bull.textMuted,
          ),
          const Gap(BullSpacing.xxs),
          BullIcon(
            BullIcons.checkCircle,
            size: 12,
            color: context.bull.success,
          ),
        ],
      ),
      ArkActivityTone.failed => BullText(
        data.status,
        role: BullTextRole.caption,
        color: context.bull.error,
      ),
      _ => BullText(
        data.status,
        role: BullTextRole.caption,
        color: context.bull.textMuted,
      ),
    };
  }
}

/// The kind of movement, in the chip style the app uses for notes.
class _KindChip extends StatelessWidget {
  final String label;

  const _KindChip(this.label);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: BullSpacing.xs,
      vertical: BullSpacing.xxs,
    ),
    decoration: BoxDecoration(
      color: context.bull.onSecondary,
      borderRadius: BorderRadius.circular(context.bullShapes.chip),
      border: Border.all(color: context.bull.secondaryFixedDim),
    ),
    child: BullText(
      label,
      role: BullTextRole.caption,
      fontWeight: FontWeight.w500,
      color: context.bull.secondary,
    ),
  );
}

final class ArkActivityGroupData {
  final String label;
  final List<ArkActivityRowData> rows;

  const ArkActivityGroupData({required this.label, required this.rows});
}

final class ArkActivityRowData {
  final int index;
  final String amount;
  final String? kind;
  final String status;
  final String semantics;
  final IconData icon;
  final ArkActivityTone tone;

  const ArkActivityRowData({
    required this.index,
    required this.amount,
    required this.kind,
    required this.status,
    required this.semantics,
    required this.icon,
    required this.tone,
  });
}

enum ArkActivityTone { neutral, settled, failed }
