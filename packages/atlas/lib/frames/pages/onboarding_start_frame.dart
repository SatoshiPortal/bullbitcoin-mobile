import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingSplashPage;
import 'package:material_ui/material_ui.dart';

class OnboardingStartFrame extends StatelessWidget {
  const OnboardingStartFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingSplashPage(
      loading: false,
      headline: 'Own your Money',
      createLabel: 'Create wallet',
      recoverLabel: 'Import wallet',
      onCreate: () {},
      onRecover: () => AtlasLink.open(context, 'start-recover-options'),
    ),
  );
}
