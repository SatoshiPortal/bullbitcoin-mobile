import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:material_ui/material_ui.dart';
import 'package:settings_pages/settings_pages.dart' show PayjoinAdvancedPage;

class SettingsPayjoinAdvancedFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsPayjoinAdvancedFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => PayjoinAdvancedPage(
      minimumInput: (initial: 10000, min: 1000, max: 21000000, onValue: (_) {}),
      expiryInput: (initial: 1440, min: 1, max: 1440, onValue: (_) {}),
      servers: const [
        'pj.bullbitcoin.com',
        'pj.bobspacebkk.com',
        'payjoin.lab.vinteum.org',
        'pj.pow.plan-b.foundation',
      ],
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
    ),
  );
}
