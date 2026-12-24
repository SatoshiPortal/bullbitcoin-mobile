import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';

/// The desktop tier renders the shared page fixtures without runtime features.
///
/// This file is only reachable from a VM build (`dart.library.io`).
final Map<String, AtlasFrameBuilder> atlasFrames = atlasPageFrames;

/// Whether this build attaches the desktop-only frames; true here.
const bool atlasHasDesktopFrames = true;
