import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SettingsPayjoinAdvancedFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsPayjoinAdvancedFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _AdvancedFixture(),
  );
}

class _AdvancedFixture extends StatefulWidget {
  const _AdvancedFixture();

  @override
  State<_AdvancedFixture> createState() => _AdvancedFixtureState();
}

class _AdvancedFixtureState extends State<_AdvancedFixture> {
  String minimum = '10000';
  String expiry = '30';

  @override
  Widget build(BuildContext context) => PayjoinAdvancedPage(
    title: 'Advanced Payjoin Settings',
    doneLabel: 'Done',
    minimum: (
      title: 'Minimum amount',
      description: 'Payjoin is declined below this amount, and the payment is received normally instead.',
      error: null,
      field: BullInputText(
        value: minimum,
        semanticLabel: 'Minimum amount',
        suffixText: 'sats',
        digitsOnly: true,
        onChanged: (value) => setState(() => minimum = value),
      ),
    ),
    expiry: (
      title: 'Session expiry',
      description: 'How long a payjoin session stays open before falling back to a normal payment.',
      error: null,
      field: BullInputText(
        value: expiry,
        semanticLabel: 'Session expiry',
        suffixText: 'min',
        digitsOnly: true,
        onChanged: (value) => setState(() => expiry = value),
      ),
    ),
    serversTitle: 'Servers',
    servers: const ['https://payjoin.example', 'https://relay.example'],
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
  );
}
