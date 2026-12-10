import 'package:material_ui/material_ui.dart';

/// The web tier: no real frame.
///
/// A real frame imports a feature package and, through it, native plugins
/// (drift, sqlite, platform channels) that cannot compile for the browser. The
/// web build therefore publishes the structure only — flows, entries and
/// placeholders — and this file must never import a feature package.
/// `test/atlas_tiers_test.dart` fails if it does.
final Map<String, Widget Function()> atlasFrames = const {};

/// Whether this build can render real app frames; false for the web tier.
const bool atlasHasRealFrames = false;
