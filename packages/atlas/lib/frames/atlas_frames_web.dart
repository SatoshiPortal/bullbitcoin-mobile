import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';

/// The web tier: the frames that compile for the browser.
///
/// Only `bull_ui` pages (`package:bull_ui/pages.dart`) belong here. An app feature package reaches drift,
/// sqlite3, platform channels or the Rust bridge, which cannot compile for the
/// browser, so those frames live in `atlas_frames_io.dart` instead.
/// `test/atlas_tiers_test.dart` fails if this file reaches a feature package.
final Map<String, AtlasFrameBuilder> atlasFrames = atlasPageFrames;

/// Whether this build attaches the desktop-only frames; false here.
const bool atlasHasDesktopFrames = false;
