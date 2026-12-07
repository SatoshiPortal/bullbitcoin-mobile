import 'package:bb_mobile/storage_owner_manifest.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:material_ui/material_ui.dart';
import 'package:startup/startup.dart';
import 'package:startup/testing.dart';

void main() {
  test('every manifest owner has a specific translated label', () {
    expect(storageOwnerManifest, hasLength(12));
    final controller = StartupProgressController(mount: (_) {});
    controller.observe(StorageCutoverStarted(storageOwnerManifest, false));
    for (final locale in [
      const Locale('en'),
      const Locale('fr'),
      const Locale('es'),
    ]) {
      final loc = lookupStartupLocalizations(locale);
      final scene = startupScene(controller, loc);
      expect(scene.owners, hasLength(storageOwnerManifest.length));
      for (final owner in scene.owners) {
        expect(owner.label, isNot(loc.setupOwnerOther), reason: owner.id);
      }
    }
    controller.close();
  });
}
