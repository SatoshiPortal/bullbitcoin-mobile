import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingSplashPage;
import 'package:material_ui/material_ui.dart';

class OnboardingSplashFrame extends StatelessWidget {
  const OnboardingSplashFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingSplashPage(
      loading: false,
      onCreate: () => AtlasLink.open(context, 'home-wallet'),
      onRecover: () => AtlasLink.open(context, 'start-recover-options'),
    ),
  );
}
