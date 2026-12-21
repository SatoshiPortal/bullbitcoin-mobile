import 'dart:async';

import 'package:bip85/src/bip85_derivation_sheet.dart';
import 'package:bip85/src/presentation/bip85_clipboard.dart';
import 'package:bip85/src/presentation/bip85_l10n.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullListRow, BullSnackBar, BullSpacing, BullTextLink, BullThemeX, Gap;
import 'package:material_ui/material_ui.dart';
import 'package:secrets/bip85.dart';

class Bip85DerivationWidget extends StatelessWidget {
  final Bip85Derivation derivation;
  final String entropy;

  /// Answers whether this screen may currently write a secret to the
  /// clipboard, read again at the moment of the write rather than at the tap.
  final bool Function() canCopy;

  final Future<void> Function(Bip85Derivation, String)? onAliasChanged;
  final Future<void> Function(Bip85Derivation)? onDerivationRevoked;
  final Future<void> Function(Bip85Derivation)? onDerivationActivated;

  const Bip85DerivationWidget({
    super.key,
    required this.derivation,
    required this.entropy,
    required this.canCopy,
    this.onAliasChanged,
    this.onDerivationRevoked,
    this.onDerivationActivated,
  });

  Future<void> _copyEntropy(BuildContext context) async {
    final copied = await Bip85Clipboard.copy(entropy, mayCopy: canCopy);
    // A refused copy must not claim the secret reached the clipboard.
    if (!copied || !context.mounted) return;
    BullSnackBar.show(context, message: context.bip85Loc.copiedToClipboard);
  }

  void _openDetails(BuildContext context) {
    unawaited(
      Bip85DerivationSheet.show(
        context: context,
        derivation: derivation,
        entropy: entropy,
        canCopy: canCopy,
        onAliasChanged: onAliasChanged,
        onDerivationRevoked: onDerivationRevoked,
        onDerivationActivated: onDerivationActivated,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.bip85Loc;
    final isRevoked = derivation.status == Bip85Status.revoked;
    final alias = derivation.alias?.trim();
    final hasAlias = alias != null && alias.isNotEmpty;
    final typeLabel = bip85ApplicationLabel(loc, derivation.application);
    final title = hasAlias ? alias : derivation.path;
    final subtitle = hasAlias
        ? '$typeLabel · ${derivation.path}'
        : '$typeLabel · #${derivation.index}';
    final allowQuickCopy = !isRevoked && canCopy();

    return BullListRow(
      title: title,
      subtitle: subtitle,
      titleColor: isRevoked ? context.bull.textMuted : null,
      onTap: () => _openDetails(context),
      tapLabel: '$title, $subtitle',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Bip85StatusBadge(status: derivation.status),
          const Gap(BullSpacing.xs),
          BullTextLink(
            text: loc.bip85DetailsLink,
            semanticsLabel: loc.bip85DetailsLink,
            onTap: () => _openDetails(context),
            onLongPress: allowQuickCopy
                ? () => unawaited(_copyEntropy(context))
                : null,
            onLongPressHint: allowQuickCopy ? loc.bip85CopySemanticLabel : null,
          ),
        ],
      ),
    );
  }
}
