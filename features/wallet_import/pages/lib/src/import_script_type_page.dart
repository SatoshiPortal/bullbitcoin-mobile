import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:primitives/primitives.dart' show ScriptType;

enum ImportScriptScanIssue {
  serverUnavailable,
  timeout,
  invalidMnemonic,
  unsupported,
  unexpected;

  String _label(ImportLocalizations loc) => switch (this) {
    serverUnavailable => loc.importMnemonicScanServerUnavailable,
    timeout => loc.importMnemonicScanTimeout,
    invalidMnemonic => loc.importMnemonicScanInvalidMnemonic,
    unsupported => loc.importMnemonicUnsupportedScript,
    unexpected => loc.importMnemonicScanUnavailable,
  };
}

typedef ImportScriptTypeData = ({
  ScriptType type,
  ({BigInt satoshis, int transactions})? balance,
  ImportScriptScanIssue? issue,
  bool isLoading,
  bool isSelected,
  VoidCallback? onSelect,
  VoidCallback? onRetry,
});

class ImportScriptTypePage extends StatelessWidget {
  final List<ImportScriptTypeData> scripts;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const ImportScriptTypePage({
    super.key,
    required this.scripts,
    required this.onBack,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    return BullPageShell(
      title: loc.importMnemonicSelectScriptType,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.xs),
          Text(
            loc.importMnemonicSyncMessage,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(BullSpacing.sm),
          for (final script in scripts) _WalletTypeCard(data: script),
          const Gap(BullSpacing.md),
        ],
      ),
      footerActions: [
        BullButton.primary(
          label: loc.importMnemonicContinue,
          onPressed: onContinue,
        ),
      ],
    );
  }
}

class _WalletTypeCard extends StatelessWidget {
  final ImportScriptTypeData data;

  const _WalletTypeCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    final title = switch (data.type) {
      ScriptType.bip84 => loc.importMnemonicSegwit,
      ScriptType.bip49 => loc.importMnemonicNestedSegwit,
      ScriptType.bip44 => loc.importMnemonicLegacy,
    };
    final summary = [
      if (data.balance case (:final satoshis, :final transactions)) ...[
        loc.importMnemonicBalanceLabel(satoshis.toString()),
        loc.importMnemonicTransactionsLabel(transactions.toString()),
      ],
      if (data.issue case final issue?) issue._label(loc),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: title,
      button: true,
      enabled: data.onSelect != null,
      selected: data.isSelected,
      onTap: data.onSelect,
      child: GestureDetector(
        excludeFromSemantics: true,
        onTap: data.onSelect,
        child: _card(context, title, summary, loc.retry),
      ),
    );
  }

  /// One wallet type row (`i-purpose`): its name, what the scan found, and
  /// a check on the chosen one.
  Widget _card(
    BuildContext context,
    String title,
    List<String> summary,
    String retryLabel,
  ) {
    final colors = context.bull;
    final type = context.bullType;
    return Container(
      constraints: const BoxConstraints(minHeight: BullSizes.rowTall),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Text(
                    title,
                    style: type.body.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (data.isLoading) ...[
                  const Gap(BullSpacing.xs),
                  const BullShimmerLine(height: 8, padding: EdgeInsets.zero),
                ],
                for (final line in summary)
                  Text(
                    line,
                    style: type.caption.copyWith(color: colors.textMuted),
                  ),
                if (data.onRetry case final retry?) ...[
                  const Gap(BullSpacing.xs),
                  BullButton.secondary(
                    size: BullButtonSize.small,
                    label: retryLabel,
                    onPressed: retry,
                    iconData: Icons.refresh,
                    iconFirst: true,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
          if (data.isSelected) ...[
            const Gap(BullSpacing.sm),
            BullGlyph(
              BullGlyphShape.check,
              size: 20,
              color: colors.primaryText,
            ),
          ],
        ],
      ),
    );
  }
}
