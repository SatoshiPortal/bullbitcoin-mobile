import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class Bip85View extends StatelessWidget {
  const Bip85View({
    super.key,
    required this.title,
    required this.warning,
    required this.mnemonicLabel,
    required this.hexLabel,
    this.onDeriveMnemonic,
    this.onDeriveHex,
    this.onBack,
    this.loading = false,
    this.derivationCount = 0,
    this.derivationBuilder,
  });

  final String title;
  final String warning;
  final String mnemonicLabel;
  final String hexLabel;
  final VoidCallback? onDeriveMnemonic;
  final VoidCallback? onDeriveHex;
  final VoidCallback? onBack;
  final bool loading;
  final int derivationCount;
  final IndexedWidgetBuilder? derivationBuilder;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          BullFadingLinearProgress(trigger: loading),
          Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.bull.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            child: Row(
              children: [
                Icon(Icons.warning, color: context.bull.warning),
                const Gap(8),
                Expanded(
                  child: Text(
                    warning,
                    style: TextStyle(color: context.bull.warning),
                  ),
                ),
              ],
            ),
          ),
          const Gap(16),
          if (derivationBuilder case final buildDerivation?
              when derivationCount > 0)
            Expanded(
              child: ListView.builder(
                itemCount: derivationCount,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.all(8),
                  child: buildDerivation(context, index),
                ),
              ),
            ),
          const Gap(16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: BullButton.secondary(
                    onPressed: onDeriveMnemonic,
                    label: mnemonicLabel,
                  ),
                ),
                Gap(MediaQuery.sizeOf(context).width * 0.01),
                Expanded(
                  child: BullButton.secondary(
                    onPressed: onDeriveHex,
                    label: hexLabel,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
