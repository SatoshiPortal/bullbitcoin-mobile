import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

void main() {
  testWidgets('BullHeaderBadge and WalletHomeTopSection badge layout', (
    t,
  ) async {
    Future<void> pump(double pad, Widget? badge) => t.pumpWidget(
      wrapWithTheme(
        MediaQuery(
          data: MediaQueryData(padding: EdgeInsets.only(top: pad)),
          child: WalletHomeTopSection(
            actions: const SizedBox(),
            badge: badge,
            totalSat: null,
            isLoading: true,
            hideAmounts: false,
            showChart: false,
            chart: const SizedBox(),
            onCloseChart: () {},
            closeChartLabel: '',
          ),
        ),
      ),
    );
    const k = Key('i');
    const badge = BullHeaderBadge(
      icon: SizedBox(key: k, width: 14, height: 14),
      label: 'Quantum Apocalypse',
    );
    final title = find.text('QUANTUM APOCALYPSE');
    final box = find.byType(BullShimmerBox);
    for (final pad in [0.0, 50.0]) {
      await pump(pad, null);
      final base = t.getTopLeft(box).dy;
      await pump(pad, badge);
      final r = t.getRect(find.byType(BullHeaderBadge));
      final top = t.getTopLeft(box).dy;
      expect(r.height, 24);
      expect(top - r.bottom, 14);
      expect(r.top, greaterThanOrEqualTo(pad + kToolbarHeight + 6));
      expect(top, greaterThanOrEqualTo(base));
      final s = t.widget<Text>(title).style;
      expect(s?.fontSize, 12);
      expect(s?.fontWeight, FontWeight.w700);
      expect(s?.letterSpacing, 1.3);
      expect(s?.color, testBullTheme.onPrimary);
      final d =
          t.widget<Container>(find.byType(Container).first).decoration
              as BoxDecoration;
      expect(d.color, testBullTheme.scrim.withValues(alpha: 0.28));
      expect(d.borderRadius, BorderRadius.circular(BullShapes.standard.badge));
      expect(
        d.border,
        Border.all(color: testBullTheme.onPrimary.withValues(alpha: 0.5)),
      );
      expect(t.getTopLeft(title).dx - t.getTopRight(find.byKey(k)).dx, 7);
      await pump(pad, null);
      expect(t.getTopLeft(box).dy, base);
    }
  });
}
