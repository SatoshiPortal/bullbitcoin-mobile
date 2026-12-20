import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class Bip85Page extends StatelessWidget {
  const Bip85Page({
    super.key,
    required this.onBack,
    required this.onDeriveMnemonic,
    required this.onDeriveHex,
    required this.loading,
    required this.derivationCount,
    required this.derivationBuilder,
  });

  final VoidCallback onBack;
  final VoidCallback? onDeriveMnemonic;
  final VoidCallback? onDeriveHex;
  final bool loading;

  /// How many derivations [derivationBuilder] can build.
  ///
  /// The page never receives the derived entropy: the caller seals each row in
  /// its own widget, so nothing secret reaches this library.
  final int derivationCount;
  final IndexedWidgetBuilder derivationBuilder;

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: Text(loc.bip85Title),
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
                      loc.bip85ExperimentalWarning,
                      style: TextStyle(color: context.bull.warning),
                    ),
                  ),
                ],
              ),
            ),
            const Gap(16),
            if (derivationCount > 0)
              Expanded(
                child: ListView.builder(
                  itemCount: derivationCount,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.all(8),
                    child: derivationBuilder(context, index),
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
                      label: loc.bip85NextMnemonic,
                    ),
                  ),
                  Gap(MediaQuery.sizeOf(context).width * 0.01),
                  Expanded(
                    child: BullButton.secondary(
                      onPressed: onDeriveHex,
                      label: loc.bip85NextHex,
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
}
