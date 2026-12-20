import 'package:bull_ui/app_theme.dart' show ThemeEx;
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullShimmerLine,
        BullText,
        BullTopBar,
        BullTypographyX,
        BullUiLocalizations,
        Gap;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show ScriptType;

enum ImportScriptScanIssue {
  serverUnavailable,
  timeout,
  invalidMnemonic,
  unsupported,
  unexpected;

  String _label(BullUiLocalizations loc) => switch (this) {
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
    final loc = BullUiLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: loc.importMnemonicSelectScriptType,
          color: context.appColors.background,
          onBack: onBack,
        ),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: .spaceEvenly,
            children: [
              BullText(
                loc.importMnemonicSyncMessage,
                style: context.bullType.body.copyWith(
                  color: context.appColors.textMuted,
                ),
                textAlign: .center,
              ),
              const Gap(24),
              Column(
                children: [
                  for (final (index, script) in scripts.indexed) ...[
                    if (index != 0) const Gap(16),
                    _WalletTypeCard(data: script),
                  ],
                ],
              ),
              const Gap(16),
              BullButton.primary(
                label: loc.importMnemonicContinue,
                onPressed: onContinue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletTypeCard extends StatelessWidget {
  final ImportScriptTypeData data;

  const _WalletTypeCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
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

  Widget _card(
    BuildContext context,
    String title,
    List<String> summary,
    String retryLabel,
  ) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: context.appColors.surface,
      border: Border.all(color: context.appColors.border, width: 1),
      boxShadow: [
        BoxShadow(
          color: context.appColors.border,
          offset: data.isSelected ? const Offset(0, 6) : const Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            children: [
              ExcludeSemantics(
                child: BullText(
                  title,
                  style: context.bullType.body.copyWith(
                    fontWeight: .w600,
                    color: context.appColors.text,
                  ),
                ),
              ),
              const Gap(8),
              if (data.isLoading)
                const BullShimmerLine(height: 8, padding: EdgeInsets.zero),
              for (final (index, line) in summary.indexed) ...[
                if (index != 0) const Gap(4),
                BullText(
                  line,
                  style: context.bullType.body.copyWith(
                    color: context.appColors.textMuted,
                  ),
                ),
              ],
              if (data.onRetry case final retry?) ...[
                const Gap(8),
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
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: .circle,
            border: Border.all(
              color: data.isSelected
                  ? context.appColors.primary
                  : context.appColors.border,
              width: 2,
            ),
            color: data.isSelected
                ? context.appColors.primary
                : context.appColors.transparent,
          ),
          child: data.isSelected
              ? Icon(Icons.circle, size: 12, color: context.appColors.onPrimary)
              : null,
        ),
      ],
    ),
  );
}
