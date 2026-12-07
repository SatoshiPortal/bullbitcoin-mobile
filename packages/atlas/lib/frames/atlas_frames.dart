import 'package:atlas/frames/wallet_home/wallet_home_frame.dart';
import 'package:material_ui/material_ui.dart';

/// Real frames, keyed by manifest id.
///
/// An entry absent from this map is shown with the placeholder card. Adding a
/// screen is one entry here plus a widget that the atlas can build without the
/// app bootstrap (fixtures, no locator).
final Map<String, Widget Function()> atlasFrames = {
  'home-wallet': () => const WalletHomeFrame(),
};
