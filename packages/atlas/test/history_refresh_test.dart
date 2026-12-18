import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

void main() {
  for (final (id, key) in [
    ('activity-list', 'sample-pending'),
    ('activity-exchange', 'exchange-Buy'),
  ]) {
    testWidgets('$id keeps the filter fixed during pull refresh', (
      tester,
    ) async {
      await mountRefreshFrame(tester, id);
      await expectFrameRefresh(
        tester,
        first: find.byKey(ValueKey(key)).first,
        stationary: find.byTooltip('Filters'),
      );
    });
  }
}
