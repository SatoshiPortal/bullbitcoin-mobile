import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:atlas/frames/wallet_home/wallet_home_frame.dart';

/// The desktop tier: the page frames plus the frames that need an app feature.
///
/// This file is only reachable from a VM build (`dart.library.io`), where the
/// feature packages and their native plugins compile. Adding a screen is one
/// entry in [atlasFrames] plus its widget under `lib/frames/<flow>/`.
final Map<String, AtlasFrameBuilder> atlasFrames = {
  ...atlasPageFrames,
  'home-wallet': (_) => const WalletHomeFrame(),
};

/// Whether this build attaches the desktop-only frames; true here.
const bool atlasHasDesktopFrames = true;
