import 'package:atlas/atlas_entry.dart';
import 'package:material_ui/material_ui.dart';

import 'atlas_frame.dart';
import 'atlas_frames_web.dart'
    if (dart.library.io) 'atlas_frames_io.dart'
    as impl;

/// Real frames, keyed by manifest id.
///
/// An entry absent from this map is shown with the placeholder card. Adding a
/// screen is one entry here plus a builder that the atlas can run without the
/// app bootstrap (fixtures, no locator).
///
/// The map has two tiers, picked by conditional import:
///
/// * the desktop build (`dart.library.io`, i.e. `make atlas-run`) attaches the
///   real frames from `atlas_frames_io.dart`; a frame may import a feature
///   package and, through it, native plugins (drift, sqlite, ...);
/// * the web build attaches the frames from `atlas_frames_web.dart`, which may
///   only reach `bull_ui` and what it depends on, so the whole atlas
///   compiles and publishes as static HTML. `test/atlas_tiers_test.dart` keeps
///   that boundary.
final Map<String, AtlasFrameBuilder> atlasFrames = impl.atlasFrames;

/// The frame of [entry], or null when this build has none for it.
Widget? atlasFrameFor(AtlasEntry entry) => atlasFrames[entry.id]?.call(entry);

/// Whether this build attaches the frames that need the app's own packages.
///
/// False on the web tier. It describes the build, not an entry: an unframed
/// entry is a placeholder on both tiers, and only the ids in
/// `atlas_desktop_only_frames.dart` add
/// `AtlasPlaceholderCard.desktopHintCopy`.
const bool atlasHasDesktopFrames = impl.atlasHasDesktopFrames;
