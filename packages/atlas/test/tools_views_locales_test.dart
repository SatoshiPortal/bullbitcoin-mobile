import 'package:atlas/frames/pages/tools_views_frame.dart';
import 'package:views_pages/views_pages.dart' show ViewsPage;
import 'package:flutter_test/flutter_test.dart';

import 'tools_locale_harness.dart';

void main() {
  loadToolsFont();

  eachToolsLocale('renders the views variants from the catalogue', (
    tester,
    locale,
    theme,
  ) async {
    for (final variant in ['personal', 'work']) {
      final loc = await pumpToolsFrame(
        tester,
        'tools-views',
        ToolsViewsFrame.new,
        locale: locale,
        theme: theme,
        variant: variant,
      );
      expect(find.byType(ViewsPage), findsOneWidget);
      expect(find.bySemanticsLabel(loc.viewsPageAdd), findsOneWidget);
      expect(find.text(loc.viewsPageActive), findsOneWidget);
      expect(find.text(loc.viewsPageProtected), findsOneWidget);
      expect(find.text(loc.viewsPageUnprotected), findsOneWidget);
      expect(find.text(loc.viewsPageBackgroundTitle), findsOneWidget);
      expect(find.text(loc.viewsPageBackgroundBody), findsOneWidget);
      expect(tester.takeException(), isNull, reason: variant);
    }
  });
}
