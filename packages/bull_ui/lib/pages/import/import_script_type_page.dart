import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

typedef ImportScriptTypeData = ({
  String title,
  List<String> summary,
  bool isLoading,
  bool isSelected,
  VoidCallback? onSelect,
  VoidCallback? onRetry,
});

class ImportScriptTypePage extends StatelessWidget {
  final String title;
  final String description;
  final String retryLabel;
  final String continueLabel;
  final List<ImportScriptTypeData> scripts;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const ImportScriptTypePage({
    super.key,
    required this.title,
    required this.description,
    required this.retryLabel,
    required this.continueLabel,
    required this.scripts,
    required this.onBack,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(BullSpacing.xs),
        Text(
          description,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
        const Gap(BullSpacing.sm),
        for (final script in scripts)
          _WalletTypeCard(data: script, retryLabel: retryLabel),
        const Gap(BullSpacing.md),
      ],
    ),
    footerActions: [
      BullButton.primary(label: continueLabel, onPressed: onContinue),
    ],
  );
}

class _WalletTypeCard extends StatelessWidget {
  final ImportScriptTypeData data;
  final String retryLabel;

  const _WalletTypeCard({required this.data, required this.retryLabel});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: data.title,
    button: true,
    enabled: data.onSelect != null,
    selected: data.isSelected,
    onTap: data.onSelect,
    child: GestureDetector(
      excludeFromSemantics: true,
      onTap: data.onSelect,
      child: _card(context),
    ),
  );

  /// One wallet type row (`i-purpose`): its name, what the scan found, and
  /// a check on the chosen one.
  Widget _card(BuildContext context) {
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
                    data.title,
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
                for (final line in data.summary)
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
