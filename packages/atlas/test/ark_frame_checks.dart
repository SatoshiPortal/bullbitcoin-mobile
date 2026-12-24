import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'refresh_frame_checks.dart';

/// Mounts the Ark frame of [id] with the viewer's fixture selection: [variant]
/// first, then whatever the frame selects. The returned map is that selection.
Future<Map<String, String>> mountArkVariant(
  WidgetTester tester,
  String id, {
  String? variant,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final frame = atlasPageFrames[id];
  if (frame == null) fail('No Atlas frame for $id');
  final selected = <String, String>{id: ?variant};
  await tester.pumpWidget(
    MaterialApp(
      theme: refreshFrameTheme(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => AtlasFixtureSelection(
            values: Map.unmodifiable(selected),
            onSelected: (entryId, value) =>
                setState(() => selected[entryId] = value),
            child: frame(atlasEntries.singleWhere((e) => e.id == id)),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return selected;
}
