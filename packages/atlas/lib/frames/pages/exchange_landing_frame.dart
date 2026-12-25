import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLandingPage;

class ExchangeLandingFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeLandingFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeLandingPage(
      onSignIn: () => AtlasLink.open(context, 'exchange-auth'),
      onCreateAccount: () => AtlasLink.open(context, 'exchange-auth'),
      onExit: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    ),
  );
}
