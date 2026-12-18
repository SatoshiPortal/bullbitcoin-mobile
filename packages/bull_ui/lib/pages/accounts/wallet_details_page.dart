import 'package:bull_ui/bull_ui.dart'
    show
        BullDetailsSkeleton,
        BullDetailsTable,
        BullDetailsTableItem,
        BullFadingLinearProgress,
        BullIcons,
        BullIdentifierSheet,
        BullListGroup,
        BullListRow,
        BullScaffold,
        BullSpacing,
        BullText,
        BullTextLink,
        BullThemeX,
        BullTypographyX,
        Gap,
        bullShortIdentifier;
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart' show SettingsPageBar;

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
    final colors = context.bull;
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
            if (deleting)
              BullFadingLinearProgress(
                height: 3,
                trigger: true,
                backgroundColor: colors.surface,
                foregroundColor: colors.primary,
              ),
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.sm,
        BullSpacing.page,
        BullSpacing.xl,
      ),
      children: [
        BullDetailsTable(
          framed: false,
          items: [for (final field in entries) _row(context, field)],
        ),
        const Gap(BullSpacing.lg),
        BullListGroup(
          children: [
            BullListRow(title: addressesLabel, onTap: onOpenAddresses),
          ],
        ),
        if (discovery case final control?) ...[
          const Gap(BullSpacing.lg),
          control,
        ],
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
