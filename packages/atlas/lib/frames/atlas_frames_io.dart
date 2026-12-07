import 'package:atlas/frames/wallet_home/wallet_home_frame.dart';
import 'package:material_ui/material_ui.dart';

/// The desktop tier: the real frames, keyed by manifest id.
///
/// This file is only reachable from a VM build (`dart.library.io`), where the
/// feature packages and their native plugins compile. Adding a screen is one
/// entry in [atlasFrames] plus its widget under `lib/frames/<flow>/`.
final Map<String, Widget Function()> atlasFrames = {
  'home-wallet': () => const WalletHomeFrame(),
};

/// Whether this build can render real app frames; true for the desktop tier.
const bool atlasHasRealFrames = true;
