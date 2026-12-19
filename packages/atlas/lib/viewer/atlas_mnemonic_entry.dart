import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullText, BullThemeX, BullUiLocalizations;
import 'package:material_ui/material_ui.dart';

/// Stands in for the sealed mnemonic entry slot: empty numbered rows, no input
/// widget and never a recovery phrase.
class AtlasMnemonicEntry extends StatelessWidget {
  static const _columns = [
    [1, 2, 3, 4, 5, 6],
    [7, 8, 9, 10, 11, 12],
  ];

  final VoidCallback onContinue;

  const AtlasMnemonicEntry({super.key, required this.onContinue});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            ExcludeSemantics(
              child: Row(
                spacing: 16,
                children: [
                  for (final column in _columns)
                    Expanded(
                      child: Column(
                        spacing: 8,
                        children: [
                          for (final index in column)
                            Container(
                              alignment: Alignment.centerLeft,
                              height: 48,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                border: Border.all(color: context.bull.border),
                              ),
                              child: BullText('$index'),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: BullButton.primary(
            label: BullUiLocalizations.of(context).importMnemonicContinue,
            onPressed: onContinue,
          ),
        ),
      ),
    ],
  );
}
