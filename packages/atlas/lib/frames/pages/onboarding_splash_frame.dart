import 'dart:convert';

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_pages/bull_pages.dart';
import 'package:material_ui/material_ui.dart';

/// The onboarding splash (`start-splash`, route `/onboarding/splash`), as a
/// real frame.
///
/// Copy is the app's English text. The logo and the background pattern are
/// stand-ins for assets the frame cannot ship; creating a wallet continues to
/// the wallet home and recovering one to the recovery options.
class OnboardingSplashFrame extends StatelessWidget {
  const OnboardingSplashFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingSplashView(
      loading: false,
      brandName: 'Bull Bitcoin',
      tagline: 'Own your Money',
      description:
          'Sovereign self custody Bitcoin wallet and Bitcoin-only exchange '
          'service.',
      logo: const Icon(
        Icons.currency_bitcoin,
        size: 72,
        color: Color(0xFFFFFFFF),
      ),
      background: MemoryImage(base64Decode(_onePixelPng)),
      createLabel: 'Create New Wallet',
      recoverLabel: 'Recover Wallet',
      advancedOptionsLabel: 'Advanced Options',
      onCreate: () => AtlasLink.open(context, 'home-wallet'),
      onRecover: () => AtlasLink.open(context, 'start-recover-options'),
      // Advanced options is a page pushed by the splash, not a manifest route:
      // the frame has no entry to show for it.
      onAdvancedOptions: () {},
    ),
  );
}

/// A single white pixel, so the pattern layer has something to draw.
const _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpe'
    'qz8AAAAASUVORK5CYII=';
