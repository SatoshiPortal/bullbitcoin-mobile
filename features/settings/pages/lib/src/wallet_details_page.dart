import 'package:bull_ui/bull_ui.dart'
    show
        BullDetailsSkeleton,
        BullDetailsTable,
        BullDetailsTableItem,
        BullFadingLinearProgress,
        BullIcons,
        BullIdentifierSheet,
        BullScaffold,
        BullSpacing,
        BullText,
        BullTextLink,
        BullThemeX,
        BullTypographyX,
        Gap,
        SettingsPageBar,
        bullShortIdentifier;
import 'package:material_ui/material_ui.dart';

typedef WalletDetailsFieldData = ({String label, String value, bool copyable});

class WalletDetailsPage extends StatelessWidget {
  const WalletDetailsPage({
    super.key,
    required this.title,
    required this.deleteLabel,
    required this.deletingMessage,
    required this.addressesLabel,
    required this.copyLabel,
    required this.copiedMessage,
    required this.onOpenAddresses,
    this.fields,
    this.discovery,
    this.errorMessage,
    this.onDelete,
    this.showDelete = false,
    this.loading = false,
    this.deleting = false,
  });

  final String title;
  final String deleteLabel;
  final String deletingMessage;
  final String addressesLabel;
  final String copyLabel;
  final String copiedMessage;
  final List<WalletDetailsFieldData>? fields;
  final Widget? discovery;
  final String? errorMessage;
  final VoidCallback onOpenAddresses;
  final VoidCallback? onDelete;
  final bool showDelete;
  final bool loading;
  final bool deleting;

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      appBar: SettingsPageBar(
        title: title,
        onBack: () => Navigator.maybePop(context),
        onAction: showDelete ? onDelete : null,
        actionIcon: showDelete ? BullIcons.deleteOutline : null,
        actionTooltip: showDelete ? deleteLabel : null,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (deleting) const BullFadingLinearProgress(trigger: true),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final colors = context.bull;
    if (deleting) {
      return Center(
        child: BullText(
          deletingMessage,
          style: context.bullType.body.copyWith(color: colors.textMuted),
        ),
      );
    }
    if (loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.page,
          vertical: BullSpacing.md,
        ),
        child: BullDetailsSkeleton(
          loadingLabel: MaterialLocalizations.of(context)
              .refreshIndicatorSemanticLabel,
        ),
      );
    }
    if (errorMessage case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: BullText(
            message,
            style: context.bullType.body.copyWith(color: colors.error),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final entries = fields;
    if (entries == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: BullSpacing.page,
              vertical: BullSpacing.sm,
            ),
            children: [
              BullDetailsTable(
                framed: false,
                items: [for (final field in entries) _row(context, field)],
              ),
            ],
          ),
        ),
        // The actions stay in reach at the foot while the details scroll.
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.page,
            vertical: BullSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullTextLink(
                text: addressesLabel,
                uppercase: true,
                textAlign: TextAlign.center,
                onTap: onOpenAddresses,
              ),
              if (discovery case final control?) ...[
                const Gap(BullSpacing.xs),
                control,
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, WalletDetailsFieldData field) {
    if (field.copyable) {
      return BullDetailsTableItem(
        label: field.label,
        mutedLabel: true,
        displayWidget: BullTextLink(
          text: bullShortIdentifier(field.value),
          semanticsLabel: '${field.label}: ${field.value}',
          textAlign: TextAlign.end,
          copyValue: field.value,
          copiedMessage: copiedMessage,
          onLongPressHint: copyLabel,
          onTap: () => BullIdentifierSheet.show(
            context,
            title: field.label,
            value: field.value,
            copyLabel: copyLabel,
            copiedMessage: copiedMessage,
          ),
        ),
      );
    }
    return BullDetailsTableItem(
      label: field.label,
      displayValue: field.value,
      mutedLabel: true,
    );
  }
}
