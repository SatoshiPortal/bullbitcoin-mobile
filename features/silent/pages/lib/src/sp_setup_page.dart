import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sp_backend_form_section.dart';

enum SpScanStartDisplay { fromNow, earlierBlock }

/// The read-only network of a Silent Payments wallet, shown in its server
/// sheet: the network is fixed by the active app network.
class SpSetupNetwork extends StatelessWidget {
  final String label;
  final String network;

  const SpSetupNetwork({super.key, required this.label, required this.network});

  @override
  Widget build(BuildContext context) =>
      BullSummaryRow.text(label: label, value: network, divider: false);
}

/// New Silent Payments wallet (prototype `sp-setup`): how the wallet history
/// starts, the servers it uses and the Create action.
class SpSetupPage extends StatelessWidget {
  final bool isBusy;
  final bool isCreating;
  final SpScanStartDisplay scanStart;
  final ValueChanged<SpScanStartDisplay>? onScanStartChanged;
  final List<SpServerRowData> servers;
  final VoidCallback? onEditServers;
  final VoidCallback? onCreate;
  final String? error;
  final VoidCallback? onBack;

  const SpSetupPage({
    super.key,
    required this.isBusy,
    required this.isCreating,
    required this.scanStart,
    required this.onScanStartChanged,
    required this.servers,
    required this.onEditServers,
    required this.onCreate,
    this.error,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    return BullPageShell(
      title: loc.silentNetworkName,
      onBack: onBack ?? () => Navigator.maybePop(context),
      progress: BullFadingLinearProgress(trigger: isBusy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.xs),
          Semantics(
            header: true,
            child: Text(
              loc.silentSetupTitle,
              style: context.bullType.pageTitle.copyWith(
                color: context.bull.text,
              ),
            ),
          ),
          const Gap(BullSpacing.xs),
          SpScanStartOptions(
            label: loc.silentSetupScanStartLabel,
            selected: scanStart.index,
            onChanged: onScanStartChanged == null
                ? null
                : (index) => onScanStartChanged?.call(
                    SpScanStartDisplay.values[index],
                  ),
            options: [
              (
                title: loc.silentSetupScanFromNowTitle,
                subtitle: loc.silentSetupScanFromNowSubtitle,
              ),
              (
                title: loc.silentSetupScanEarlierTitle,
                subtitle: loc.silentSetupScanEarlierSubtitle,
              ),
            ],
          ),
          BullSectionHeader(
            title: loc.silentServerSection,
            padding: const EdgeInsetsDirectional.only(
              top: BullSpacing.lg,
              bottom: BullSpacing.xxs,
            ),
          ),
          SpServerRows(servers: servers, onTap: onEditServers),
          if (error case final message?) ...[
            const Gap(BullSpacing.md),
            BullText(
              message,
              role: BullTextRole.body,
              fontWeight: FontWeight.w500,
              color: context.bull.error,
              textAlign: TextAlign.center,
              maxLines: 5,
            ),
          ],
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: BullButton.primary(
        label: loc.silentCreateButton,
        uppercase: true,
        loading: isCreating,
        onPressed: onCreate,
      ),
    );
  }
}

/// The wallet history choice (prototype `sp-setup` "Wallet history"): one row
/// per option, the selected one checked.
class SpScanStartOptions extends StatelessWidget {
  final String label;
  final List<({String title, String subtitle})> options;
  final int selected;
  final ValueChanged<int>? onChanged;

  const SpScanStartOptions({
    super.key,
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      BullSectionHeader(
        title: label,
        padding: const EdgeInsetsDirectional.only(
          top: BullSpacing.lg,
          bottom: BullSpacing.xxs,
        ),
      ),
      BullListGroup(
        children: [
          for (final (index, option) in options.indexed)
            SpChoiceRow(
              title: option.title,
              subtitle: option.subtitle,
              selected: index == selected,
              onTap: onChanged == null || index == selected
                  ? null
                  : () => onChanged?.call(index),
              enabled: onChanged != null,
            ),
        ],
      ),
    ],
  );
}

/// A tall single-choice row with a check on the selected option (prototype
/// `.li.tall.sel`). Announced as a selectable item of an exclusive group.
class SpChoiceRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  const SpChoiceRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.rowTall),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: type.body.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Gap(2),
                  Text(
                    subtitle,
                    style: type.caption.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            const Gap(BullSpacing.sm),
            SizedBox.square(
              dimension: BullSpacing.lg,
              child: selected
                  ? BullIcon(BullIcons.check, size: 20, color: colors.text)
                  : null,
            ),
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: title,
      hint: subtitle,
      button: true,
      enabled: enabled,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: onTap, child: row),
        ),
      ),
    );
  }
}
