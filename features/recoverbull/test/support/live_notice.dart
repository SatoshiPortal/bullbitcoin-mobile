import 'package:flutter_test/flutter_test.dart';

int liveNoticeId(String text) {
  final nodes = find.semantics.byPredicate((node) {
    final data = node.getSemanticsData();
    return !node.isMergedIntoParent &&
        data.flagsCollection.isLiveRegion &&
        data.label.contains(text);
  });
  expect(nodes, findsOneWidget, reason: 'Single live region for "$text"');
  return nodes.evaluate().single.id;
}
