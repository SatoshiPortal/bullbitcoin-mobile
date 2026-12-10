import 'package:bull_ui/app_theme.dart' show ThemeEx;
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullShimmerLine,
        BullText,
        BullTopBar,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

typedef ImportScriptTypeData = ({
  String title,
  List<String> summary,
  bool isLoading,
  bool isSelected,
  VoidCallback? onSelect,
  VoidCallback? onRetry,
});

class ImportScriptTypeView extends StatelessWidget {
  final String title;
  final String description;
  final String retryLabel;
  final String continueLabel;
  final List<ImportScriptTypeData> scripts;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

  const ImportScriptTypeView({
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        title: title,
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
              description,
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
                  _WalletTypeCard(data: script, retryLabel: retryLabel),
                ],
              ],
            ),
            const Gap(16),
            BullButton.primary(label: continueLabel, onPressed: onContinue),
          ],
        ),
      ),
    ),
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

  Widget _card(BuildContext context) => Container(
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
                  data.title,
                  style: context.bullType.body.copyWith(
                    fontWeight: .w600,
                    color: context.appColors.text,
                  ),
                ),
              ),
              const Gap(8),
              if (data.isLoading)
                const BullShimmerLine(height: 8, padding: EdgeInsets.zero),
              for (final (index, line) in data.summary.indexed) ...[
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
