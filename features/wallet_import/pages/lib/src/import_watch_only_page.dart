import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

enum ImportWatchOnlyIssue {
  noWalletSelected,
  labelRequired,
  invalidFormat,
  importFailed,
  networkMismatch,
  alreadyExists;

  String message(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    return switch (this) {
      noWalletSelected => loc.importWatchOnlyErrorNoWalletSelected,
      labelRequired => loc.importWatchOnlyErrorLabelRequired,
      invalidFormat => loc.importWatchOnlyErrorInvalidFormat,
      importFailed => loc.importWatchOnlyErrorImportFailed,
      networkMismatch => loc.importWatchOnlyErrorNetworkMismatch,
      alreadyExists => loc.importWatchOnlyErrorAlreadyExists,
    };
  }
}

/// One fact read from the pasted key: a muted caption over its value, with an
/// optional confirmation badge, a second fact at the end of the row, an inline
/// link beside the caption, and a chevron when the fact can be changed.
final class ImportWatchOnlyFact {
  final String caption;
  final String value;
  final String? badge;
  final ({String caption, String value})? trailing;
  final ({String label, VoidCallback onTap})? link;
  final String? linkCopyValue;
  final String? linkCopiedMessage;
  final VoidCallback? onTap;

  const ImportWatchOnlyFact({
    required this.caption,
    required this.value,
    this.badge,
    this.trailing,
    this.link,
    this.linkCopyValue,
    this.linkCopiedMessage,
    this.onTap,
  });
}

/// What the page shows once the pasted key is understood.
final class ImportWatchOnlyDetails {
  final List<ImportWatchOnlyFact> facts;
  final String? warningTitle;
  final String? warning;
  final String labelTitle;
  final String labelHint;
  final String label;
  final ValueChanged<String> onLabelChanged;

  const ImportWatchOnlyDetails({
    required this.facts,
    required this.labelTitle,
    required this.labelHint,
    required this.label,
    required this.onLabelChanged,
    this.warningTitle,
    this.warning,
  });
}

/// Watch-only import (`i-watch`): the pasted or scanned public key, what the
/// app read from it, the wallet's label and the action that adds it.
class ImportWatchOnlyPage extends StatelessWidget {
  final String input;
  final ImportWatchOnlyIssue? issue;
  final ImportWatchOnlyDetails? details;
  final VoidCallback onBack;
  final ValueChanged<String> onChanged;
  final VoidCallback onScan;
  final VoidCallback onPaste;

  /// Empties a filled field; null locks the field to a key the flow supplied.
  final VoidCallback? onClear;
  final VoidCallback? onSubmit;

  const ImportWatchOnlyPage({
    super.key,
    required this.input,
    required this.onBack,
    required this.onChanged,
    required this.onScan,
    required this.onPaste,
    required this.onSubmit,
    this.onClear,
    this.issue,
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    final clear = onClear;
    return BullPageShell(
      title: loc.importWalletWatchOnly,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullSectionHeader(
            title: loc.importWatchOnlyInputTitle,
            padding: const EdgeInsetsDirectional.only(bottom: BullSpacing.xs),
          ),
          BullPaymentDestinationInput(
            value: input,
            enabled: clear != null,
            hint: loc.importWatchOnlyPasteHint,
            onChanged: onChanged,
            pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
            scanLabel: loc.silentScan,
            clearLabel: loc.silentClearButton,
            onPaste: onPaste,
            onScan: onScan,
            onClear: clear ?? _ignore,
            error: issue?.message(context),
          ),
          if (details case final details?) ...[
            const Gap(BullSpacing.sm),
            BullListGroup(
              children: [
                for (final fact in details.facts) _FactRow(fact: fact),
              ],
            ),
            if (details.warning case final warning?) ...[
              const Gap(BullSpacing.sm),
              BullNotice(
                title: details.warningTitle,
                body: warning,
                tone: BullNoticeTone.warning,
              ),
            ],
            BullSectionHeader(title: details.labelTitle),
            BullInputText(
              value: details.label,
              hint: details.labelHint,
              semanticLabel: details.labelTitle,
              onChanged: details.onLabelChanged,
              maxLines: 1,
            ),
            const Gap(BullSpacing.md),
          ],
        ],
      ),
      footerActions: [
        BullButton.primary(
          label: loc.importWatchOnlyAddWallet,
          onPressed: onSubmit,
        ),
      ],
    );
  }
}

void _ignore() {}

class _FactRow extends StatelessWidget {
  final ImportWatchOnlyFact fact;

  const _FactRow({required this.fact});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final caption = type.label.copyWith(color: colors.textMuted);
    final value = type.body.copyWith(
      color: colors.text,
      fontWeight: FontWeight.w600,
    );
    final onTap = fact.onTap;

    final leading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(child: Text(fact.caption, style: caption)),
            if (fact.link case final link?) ...[
              const Gap(BullSpacing.xs),
              BullTextLink(
                text: link.label,
                onTap: link.onTap,
                copyValue: fact.linkCopyValue,
                copiedMessage: fact.linkCopiedMessage,
              ),
            ],
          ],
        ),
        Row(
          children: [
            Flexible(child: Text(fact.value, style: value)),
            if (fact.badge case final badge?) ...[
              const Gap(BullSpacing.xs),
              BullBadge(
                label: badge,
                uppercase: true,
                background: colors.successContainer,
                foreground: colors.success,
              ),
            ],
          ],
        ),
      ],
    );

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.rowCompact),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
        child: Row(
          children: [
            Expanded(child: leading),
            if (fact.trailing case final trailing?) ...[
              const Gap(BullSpacing.sm),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(trailing.caption, style: caption),
                  Text(trailing.value, style: value),
                ],
              ),
            ],
            if (onTap != null) ...[
              const Gap(BullSpacing.xs),
              BullGlyph(
                BullGlyphShape.chevronRight,
                size: 18,
                color: colors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );

    if (onTap == null) return row;
    return Semantics(
      container: true,
      button: true,
      enabled: true,
      label: fact.caption,
      value: fact.value,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}
