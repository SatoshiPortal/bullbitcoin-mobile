import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullCopyField,
        BullFadingLinearProgress,
        BullIcon,
        BullIcons,
        BullText,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

typedef WalletDetailsFieldData = ({String label, String value, bool copyable});

class WalletDetailsView extends StatelessWidget {
  const WalletDetailsView({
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        if (showDelete)
          IconButton(
            tooltip: deleteLabel,
            onPressed: onDelete,
            icon: const BullIcon(BullIcons.deleteOutline),
          ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: deleting || loading,
          backgroundColor: context.appColors.surface,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: SafeArea(child: _body(context)),
  );

  Widget _body(BuildContext context) {
    if (deleting) {
      return Center(
        child: BullText(
          deletingMessage,
          style: context.bullType.body.copyWith(
            color: context.appColors.textMuted,
          ),
        ),
      );
    }
    if (loading) return const SizedBox.shrink();
    if (errorMessage case final message?) return Center(child: Text(message));
    final entries = fields;
    if (entries == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i != 0) const SizedBox(height: 18),
          _field(context, entries[i]),
        ],
        const Gap(32),
        if (discovery case final button?) ...[button, const Gap(16)],
        BullButton.secondary(label: addressesLabel, onPressed: onOpenAddresses),
      ],
    );
  }

  Widget _field(BuildContext context, WalletDetailsFieldData field) => Column(
    crossAxisAlignment: .start,
    children: [
      BullText(
        field.label,
        style: context.bullType.body
            .copyWith(fontWeight: FontWeight.w500)
            .copyWith(color: context.appColors.textMuted),
      ),
      const Gap(4),
      if (field.copyable)
        BullCopyField(
          text: field.value,
          copiedMessage: copiedMessage,
          copyLabel: copyLabel,
        )
      else
        BullText(
          field.value,
          style: context.bullType.body.copyWith(
            color: context.appColors.onSurface,
          ),
        ),
    ],
  );
}
