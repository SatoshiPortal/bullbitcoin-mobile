import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExchangeAccountField = ({
  String label,
  String value,
  VoidCallback? onCopy,
});

class ExchangeAccountInfoPage extends StatelessWidget {
  final String title;
  final List<ExchangeAccountField> fields;
  final bool loading;
  final String? error;
  final String retryLabel;
  final String copyLabel;
  final VoidCallback? onRetry;
  final VoidCallback onBack;

  const ExchangeAccountInfoPage({
    required this.title,
    required this.fields,
    this.loading = false,
    this.error,
    required this.retryLabel,
    required this.copyLabel,
    this.onRetry,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      body: Column(
        children: [
          BullFadingLinearProgress(
            trigger: loading,
            backgroundColor: context.bull.surface,
            foregroundColor: context.bull.primary,
          ),
          Expanded(child: _buildContent(context)),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    if (fields.isEmpty) {
      if (loading) return const SizedBox.shrink();
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (error case final message?)
              BullText(
                message,
                style: context.bullType.body.copyWith(
                  color: context.bull.error,
                ),
              ),
            if (onRetry case final retry?) ...[
              const Gap(BullSpacing.md),
              BullButton.secondary(label: retryLabel, onPressed: retry),
            ],
          ],
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(BullSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Gap(BullSpacing.sm),
            for (var i = 0; i < fields.length; i++) ...[
              if (i > 0) const Gap(BullSpacing.xl),
              _buildInfoField(
                context,
                fields[i].label,
                fields[i].value,
                onCopy: fields[i].onCopy,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInfoField(
    BuildContext context,
    String label,
    String value, {
    VoidCallback? onCopy,
  }) {
    return Column(
      crossAxisAlignment: .start,
      children: [
        Row(
          children: [
            BullText(
              label,
              style: context.bullType.subtitle
                  .copyWith(fontWeight: FontWeight.w500)
                  .copyWith(
                    color: context.bull.onSurfaceVariant,
                    fontWeight: .w500,
                  ),
            ),
            const Spacer(),
            if (onCopy != null)
              Row(
                mainAxisSize: .min,
                children: [
                  BullText(
                    value,
                    style: context.bullType.body
                        .copyWith(fontWeight: FontWeight.w500)
                        .copyWith(
                          color: context.bull.secondary,
                          fontWeight: .w700,
                        ),
                  ),
                  const Gap(BullSpacing.xs),
                  IconButton(
                    tooltip: copyLabel,
                    onPressed: onCopy,
                    alignment: Alignment.centerRight,
                    padding: EdgeInsets.zero,
                    icon: BullIcon(
                      BullIcons.contentCopy,
                      size: 18,
                      color: context.bull.primary,
                    ),
                  ),
                ],
              )
            else
              BullText(
                value,
                style: context.bullType.body
                    .copyWith(fontWeight: FontWeight.w500)
                    .copyWith(color: context.bull.secondary, fontWeight: .w700),
              ),
          ],
        ),
        const Gap(BullSpacing.sm),
        Container(
          width: double.infinity,
          height: 1,
          color: context.bull.border,
        ),
      ],
    );
  }
}
