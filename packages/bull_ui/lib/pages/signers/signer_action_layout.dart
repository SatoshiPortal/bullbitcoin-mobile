import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show EdgeInsetsDirectional, SelectableText;

/// Resolved copy for one hardware signer screen.
final class SignerActionCopy {
  final String title;
  final String headline;
  final String detail;

  const SignerActionCopy({
    required this.title,
    required this.headline,
    required this.detail,
  });
}

/// A missing action is not rendered. A supplied label with no callback can
/// represent an unavailable action in the atlas.
typedef SignerActionControl = ({String label, VoidCallback? onPressed});

/// How far the device operation has got, for the status row's dot.
enum SignerActionStage { idle, busy, success, failure }

/// The current step and its explanation, shown once the operation started.
typedef SignerActionStatus = ({String title, String detail});

/// The wallet type choice offered before a hardware import.
typedef SignerWalletTypeData = ({
  String label,
  List<({String value, String title, String subtitle})> options,
  String selected,
  ValueChanged<String> onSelected,
});

/// One hardware signer operation (`i-hw-ledger`): what to do on the device, a
/// status row once the app is looking for it, device-specific [details], the
/// wallet type for an import, and the actions pinned at the bottom.
class SignerActionLayout extends StatelessWidget {
  final SignerActionCopy copy;
  final SignerActionStage stage;
  final SignerActionStatus? status;

  /// A blocking condition the user has to fix first (`i-hw-ble-off`), shown
  /// as a warning in place of the status row.
  final String? notice;
  final Widget? details;
  final SignerWalletTypeData? walletType;
  final VoidCallback? onBack;
  final SignerActionControl? primary;
  final SignerActionControl? permissions;
  final SignerActionControl? help;

  const SignerActionLayout({
    super.key,
    required this.copy,
    required this.stage,
    required this.onBack,
    this.status,
    this.notice,
    this.details,
    this.walletType,
    this.primary,
    this.permissions,
    this.help,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return BullPageShell(
      title: copy.title,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.lg),
          // Shown uppercase, announced in its original casing.
          Semantics(
            header: true,
            label: copy.headline,
            child: ExcludeSemantics(
              child: Text(
                copy.headline.toUpperCase(),
                style: type.pageTitle.copyWith(color: colors.text),
              ),
            ),
          ),
          const Gap(BullSpacing.xs),
          Text(copy.detail, style: type.body.copyWith(color: colors.textMuted)),
          if (status case final status?) ...[
            const Gap(BullSpacing.lg),
            _SignerStatus(
              title: status.title,
              detail: status.detail,
              stage: stage,
            ),
          ],
          if (notice case final notice?) ...[
            const Gap(BullSpacing.md),
            Semantics(
              liveRegion: true,
              child: BullNotice(body: notice, tone: BullNoticeTone.warning),
            ),
          ],
          if (details case final details?) ...[
            const Gap(BullSpacing.lg),
            details,
          ],
          if (walletType case final walletType?) ...[
            BullSectionHeader(
              title: walletType.label,
              padding: const EdgeInsetsDirectional.only(
                top: BullSpacing.lg,
                bottom: BullSpacing.xs,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final option in walletType.options)
                  BullPickerRow(
                    key: ValueKey(option.title),
                    label: option.title,
                    subtitle: option.subtitle,
                    selected: option.value == walletType.selected,
                    onPressed: () => walletType.onSelected(option.value),
                  ),
              ],
            ),
          ],
          const Gap(BullSpacing.md),
        ],
      ),
      footer: primary == null && permissions == null && help == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (primary case final action?)
                  BullButton.primary(
                    label: action.label,
                    onPressed: action.onPressed,
                  ),
                if (permissions case final action?) ...[
                  if (primary != null) const Gap(BullSpacing.xs),
                  BullButton.secondary(
                    label: action.label,
                    onPressed: action.onPressed,
                  ),
                ],
                if (help case final action?)
                  Center(
                    child: action.onPressed == null
                        ? Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: BullSpacing.sm,
                            ),
                            child: Text(
                              action.label,
                              style: type.body.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                          )
                        : BullTextLink(
                            text: action.label,
                            onTap: action.onPressed ?? () {},
                            textAlign: TextAlign.center,
                          ),
                  ),
              ],
            ),
    );
  }
}

class _SignerStatus extends StatelessWidget {
  final String title;
  final String detail;
  final SignerActionStage stage;

  const _SignerStatus({
    required this.title,
    required this.detail,
    required this.stage,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final dot = switch (stage) {
      SignerActionStage.idle => colors.outline,
      SignerActionStage.busy => colors.warning,
      SignerActionStage.success => colors.success,
      SignerActionStage.failure => colors.error,
    };
    final busy = stage == SignerActionStage.busy;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: ExcludeSemantics(
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          ),
        ),
        const Gap(BullSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  title,
                  style: type.body.copyWith(
                    color: colors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(detail, style: type.label.copyWith(color: colors.textMuted)),
              const Gap(BullSpacing.xs),
              ExcludeSemantics(
                excluding: !busy,
                child: BullFadingLinearProgress(
                  height: 4,
                  trigger: busy,
                  backgroundColor: colors.outlineVariant,
                  foregroundColor: colors.primary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// An address to compare with the device screen, grouped in fours.
class SignerAddressCard extends StatelessWidget {
  final String label;
  final String value;
  final String? instruction;

  const SignerAddressCard({
    super.key,
    required this.label,
    required this.value,
    this.instruction,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullText(
        label,
        style: context.bullType.label,
        color: context.bull.textMuted,
      ),
      const Gap(BullSpacing.xs),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(BullSpacing.md),
        decoration: BoxDecoration(
          color: context.bull.surfaceBright,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: context.bull.outline),
        ),
        child: SelectableText(
          groupSignerAddress(value),
          style: context.bullType.subtitle,
        ),
      ),
      if (instruction case final text?) ...[
        const Gap(BullSpacing.xs),
        BullText(
          text,
          style: context.bullType.label,
          color: context.bull.textMuted,
        ),
      ],
    ],
  );
}

String groupSignerAddress(String address) =>
    address.replaceAllMapped(RegExp('.{1,4}'), (m) => '${m.group(0)} ').trim();
