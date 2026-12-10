import 'package:material_ui/material_ui.dart';

import 'atlas_frames_web.dart'
    if (dart.library.io) 'atlas_frames_io.dart'
    as impl;

/// Real frames, keyed by manifest id.
///
/// An entry absent from this map is shown with the placeholder card. Adding a
/// screen is one entry here plus a widget that the atlas can build without the
/// app bootstrap (fixtures, no locator).
///
/// The map has two tiers, picked by conditional import:
///
/// * the desktop build (`dart.library.io`, i.e. `make atlas-run`) attaches the
///   real frames from `atlas_frames_io.dart`; a frame may import a feature
///   package and, through it, native plugins (drift, sqlite, ...);
/// * the web build attaches the empty map from `atlas_frames_web.dart`, which
///   imports no app feature package, so the whole atlas structure compiles and
///   publishes as static HTML. `test/atlas_tiers_test.dart` keeps that boundary.
final Map<String, Widget Function()> atlasFrames = impl.atlasFrames;

/// Whether this build can render real app frames at all.
///
/// False on the web tier: [atlasFrames] is empty there, so the viewer adds
/// `AtlasPlaceholderCard.desktopHintCopy` to every placeholder.
const bool atlasHasRealFrames = impl.atlasHasRealFrames;
