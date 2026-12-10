import 'package:atlas/atlas_app.dart';
import 'package:flutter/widgets.dart';

/// Dev-only entrypoint for the app atlas viewer.
///
///     cd packages/atlas && fvm flutter run -d linux
///     make atlas-run
///
/// Nothing in the release app depends on this package; the viewer starts
/// without the app bootstrap, the locator or any native library.
void main() => runApp(const AtlasApp());
