import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAuthFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAuthFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeAuthView.unavailable(
      title: 'BULL Exchange',
      message: 'Trading is unavailable.',
      retryLabel: 'Retry',
      onExit: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),
      onRetry: () {},
    ),
  );
}
