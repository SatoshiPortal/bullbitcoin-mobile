import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';

/// The web tier: the frames that compile for the browser.
///
/// Both the web and desktop tiers use fixture data, not runtime features.
final Map<String, AtlasFrameBuilder> atlasFrames = atlasPageFrames;

/// Whether this build attaches the desktop-only frames; false here.
const bool atlasHasDesktopFrames = false;
