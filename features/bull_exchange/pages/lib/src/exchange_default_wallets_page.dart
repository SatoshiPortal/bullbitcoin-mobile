import '../generated/l10n/exchange_localizations.dart'
    show ExchangeLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show StringFormatting;

class ExchangeDefaultWalletsPage extends StatelessWidget {
  final Widget editor;
  final VoidCallback onBack;

  const ExchangeDefaultWalletsPage({
    required this.editor,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      body: SafeArea(
        child: Column(
          children: [
            BullTopBar(
              title: ExchangeLocalizations.of(context)
                  .exchangeBitcoinWalletsTitle,
              onBack: onBack,
            ),
            Expanded(child: editor),
          ],
        ),
      ),
    );
  }
}

/// One default wallet as the list shows it: its rail, and its address once
/// set. [onTap] opens its editor.
typedef ExchangeDefaultWalletRow = ({
  IconData icon,
  Color? iconColor,
  String title,
  String? address,
  VoidCallback? onTap,
});

/// Prototype `ex-payout`: a line on what the defaults are for, then one row
/// per rail with its address shortened, or "Not set" and a red "Add".
class ExchangeDefaultWalletsEditor extends StatelessWidget {
  final List<ExchangeDefaultWalletRow> rows;
  final bool showDescription;
  final EdgeInsetsGeometry padding;
  final Widget? footer;

  const ExchangeDefaultWalletsEditor({
    required this.rows,
    this.showDescription = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: BullSpacing.page,
      vertical: BullSpacing.sm,
    ),
    this.footer,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDescription) ...[
                Text(
                  ExchangeLocalizations.of(context)
                      .exchangeBitcoinWalletsDescription,
                  style: context.bullType.body.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
                const Gap(BullSpacing.md),
              ],
              BullListGroup(
                children: [for (final row in rows) _row(context, row)],
              ),
              if (footer case final footer?) ...[
                const Gap(BullSpacing.lg),
                footer,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, ExchangeDefaultWalletRow row) {
    final address = row.address;
    final loc = ExchangeLocalizations.of(context);
    final subtitle = address == null
        ? loc.exchangeDefaultWalletNotSet
        : StringFormatting.truncateMiddle(
            address,
            head: 8,
            tail: 7,
            placeholder: '…',
          );
    // One control per rail: the name, the address or "Not set", and Add.
    return MergeSemantics(
      child: Semantics(
        button: row.onTap != null,
        child: BullListRow(
          leading: BullIcon(
            row.icon,
            size: 22,
            color: row.iconColor ?? context.bull.text,
          ),
          title: row.title,
          subtitle: subtitle,
          density: BullListRowDensity.tall,
          onTap: row.onTap,
          enabled: row.onTap != null,
          showChevron: address != null,
          trailing: address == null
              ? Text(
                  loc.exchangeDefaultWalletAdd,
                  style: context.bullType.label.copyWith(
                    color: context.bull.primaryText,
                    fontWeight: FontWeight.w700,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

final class ExchangeDefaultWalletsContinueButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const ExchangeDefaultWalletsContinueButton({
    required this.onPressed,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullButton.primary(
    uppercase: true,
    label: ExchangeLocalizations.of(context).continueButton,
    onPressed: onPressed,
  );
}

/// Prototype `ex-payout-edit`: one rail's address field (with its own paste
/// and scan), a red "Delete this address" once one is saved, and Cancel and
/// Save. [problem] shows in red over the actions.
class ExchangeDefaultWalletEditPage extends StatelessWidget {
  final String title;
  final Widget field;
  final String? problem;
  final String cancelLabel;
  final VoidCallback? onCancel;
  final ({String label, VoidCallback? onPressed, bool loading}) primary;
  final ({String label, VoidCallback? onPressed})? delete;
  final bool busy;
  final VoidCallback onBack;

  const ExchangeDefaultWalletEditPage({
    required this.title,
    required this.field,
    required this.cancelLabel,
    required this.onCancel,
    required this.primary,
    required this.onBack,
    this.problem,
    this.delete,
    this.busy = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final remove = delete;
    return BullPageShell(
      title: title,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: busy),
      body: Padding(
        padding: const EdgeInsets.only(top: BullSpacing.sm),
        child: field,
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (problem case final problem?) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: context.bullType.body.copyWith(
                  color: context.bull.error,
                ),
              ),
            ),
            const Gap(BullSpacing.sm),
          ],
          if (remove != null) ...[
            Center(
              child: switch (remove.onPressed) {
                final onDelete? => BullTextLink(
                  text: remove.label,
                  textAlign: TextAlign.center,
                  onTap: onDelete,
                ),
                null => Text(
                  remove.label,
                  style: context.bullType.body.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              },
            ),
            const Gap(BullSpacing.sm),
          ],
          Row(
            children: [
              Expanded(
                child: BullButton.secondary(
                  label: cancelLabel,
                  uppercase: true,
                  onPressed: onCancel,
                ),
              ),
              const Gap(BullSpacing.sm),
              Expanded(
                child: BullButton.primary(
                  label: primary.label,
                  uppercase: true,
                  loading: primary.loading,
                  onPressed: primary.onPressed,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
