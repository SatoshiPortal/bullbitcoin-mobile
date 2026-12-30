import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'each wallet kind is a coloured square, never a logo ($theme)',
      (tester) async {
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(theme),
            home: Builder(
              builder: (built) {
                context = built;
                return Row(
                  children: [
                    for (final kind in BullWalletBadgeKind.values)
                      BullWalletBadge(key: ValueKey(kind), kind: kind),
                  ],
                );
              },
            ),
          ),
        );

        final colors = context.bull;
        final expected = {
          BullWalletBadgeKind.bitcoin: colors.bitcoinOrange,
          BullWalletBadgeKind.silent: colors.bitcoinOrange,
          BullWalletBadgeKind.liquid: colors.liquidTeal,
          BullWalletBadgeKind.ark: colors.arkBlue,
          BullWalletBadgeKind.device: colors.textMuted,
        };
        for (final MapEntry(key: kind, value: color) in expected.entries) {
          final badge = find.byKey(ValueKey(kind));
          final box = tester.widget<Container>(
            find.descendant(of: badge, matching: find.byType(Container)),
          );
          final decoration = switch (box.decoration) {
            final BoxDecoration d => d,
            _ => fail('no BoxDecoration'),
          };
          expect(decoration.color, color, reason: kind.name);
          expect(
            decoration.borderRadius,
            BorderRadius.circular(context.bullShapes.badge),
          );
          expect(
            tester.getSize(badge),
            const Size.square(BullWalletMarker.defaultSize),
          );
        }
        expect(find.byType(Icon), findsNothing);
        expect(find.byType(Image), findsNothing);
      },
    );
  }
}
