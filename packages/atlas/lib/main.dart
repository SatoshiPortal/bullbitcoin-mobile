import 'package:atlas/atlas_app.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Dev-only entrypoint for the app atlas viewer.
///
///     cd packages/atlas && fvm flutter run -d linux
///     make atlas-run
///
/// Nothing in the release app depends on this package; the viewer starts
/// without the app bootstrap, the locator or any native library.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // A published atlas has to expose the framed page's semantics tree: a web
  // build otherwise waits for the reader to ask for it (Flutter's "Enable
  // accessibility" placeholder), and an accessibility snapshot — or an agent
  // reading the page by name — sees an empty tree until then. The handle is
  // deliberately never disposed: it lives as long as the session.
  SemanticsBinding.instance.ensureSemantics();
  runApp(const AtlasApp());
}
