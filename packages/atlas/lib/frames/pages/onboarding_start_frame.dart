import 'dart:convert';

import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingStartFrame extends StatelessWidget {
  const OnboardingStartFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingSplashPage(
      loading: false,
      brandName: 'Bull Bitcoin',
      tagline: 'Own your Money',
      description: 'Sovereign self custody Bitcoin wallet and Bitcoin-only exchange service.',
      logo: Icon(
        Icons.currency_bitcoin,
        size: 72,
        color: Theme.of(context).colorScheme.onPrimary,
      ),
      background: _background,
      createLabel: 'Create New Wallet',
      recoverLabel: 'Recover Wallet',
      advancedOptionsLabel: 'Advanced Options',
      onCreate: () {},
      onRecover: () => AtlasLink.open(context, 'start-recover-options'),
      onAdvancedOptions: () {},
    ),
  );

  static final _background = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpe'
      'qz8AAAAASUVORK5CYII=',
    ),
  );
}
