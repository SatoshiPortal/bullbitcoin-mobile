import 'package:bull_ui/bull_ui.dart' show BullPatternBackground;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeDashboardTop;
import 'package:flutter_test/flutter_test.dart';

import 'refresh_frame_checks.dart';

void main() {
  testWidgets('Exchange keeps the band behind its moving content', (
    tester,
  ) async {
    await mountRefreshFrame(tester, 'exchange-dashboard');
    await expectFrameRefresh(
      tester,
      first: find.text('Recurring buy'),
      slow: find.byType(ExchangeDashboardTop),
      stationary: find
          .descendant(
            of: find.byType(ExchangeDashboardTop),
            matching: find.byType(BullPatternBackground),
          )
          .first,
      start: find.text('120,504.84'),
    );
  });
}
