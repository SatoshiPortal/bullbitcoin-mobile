import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _fake24Words = [
  'alpha01',
  'bravo02',
  'charlie03',
  'delta04',
  'echo05',
  'foxtrot06',
  'golf07',
  'hotel08',
  'india09',
  'juliet10',
  'kilo11',
  'lima12',
  'mike13',
  'november14',
  'oscar15',
  'papa16',
  'quebec17',
  'romeo18',
  'sierra19',
  'tango20',
  'uniform21',
  'victor22',
  'whiskey23',
  'counterrevolutionary',
];

void main() {
  testWidgets(
    'patched 24-word mnemonic row layout does not overflow at textScaler 2.0',
    (tester) async {
      tester.view.physicalSize = const Size(402 * 2, 874 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(402, 874),
              textScaler: TextScaler.linear(2.0),
            ),
            child: Scaffold(
              body: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: 12,
                itemBuilder: (context, row) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _PatchedMnemonicWordRow(
                        number: row + 1,
                        word: _fake24Words[row],
                      ),
                      _PatchedMnemonicWordRow(
                        number: row + 13,
                        word: _fake24Words[row + 12],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}

class _PatchedMnemonicWordRow extends StatelessWidget {
  const _PatchedMnemonicWordRow({required this.number, required this.word});

  final int number;
  final String word;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 28,
              child: BullText(
                '$number',
                style: context.bullType.compactHeading.copyWith(
                  color: colors.primaryText,
                ),
              ),
            ),
            const Gap(8),
            Expanded(
              child: BullText(word, style: context.bullType.body, maxLines: 2),
            ),
          ],
        ),
      ),
    );
  }
}
