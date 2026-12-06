import 'package:bb_mobile/atlas/atlas_app.dart';
import 'package:flutter/widgets.dart';

/// Dev-only entrypoint for the app atlas viewer.
///
///     fvm flutter run -t lib/main_atlas.dart
///
/// Nothing in the release app imports this file or `lib/atlas/`; the viewer
/// starts without the app bootstrap, the locator or any native library.
void main() => runApp(const AtlasApp());
