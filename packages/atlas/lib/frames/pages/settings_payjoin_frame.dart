import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';

class SettingsPayjoinFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsPayjoinFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _PayjoinFixture(),
  );
}

class _PayjoinFixture extends StatefulWidget {
  const _PayjoinFixture();

  @override
  State<_PayjoinFixture> createState() => _PayjoinFixtureState();
}

class _PayjoinFixtureState extends State<_PayjoinFixture> {
  final values = <String, bool>{
    'Send': true,
    'Receive': false,
    'Buy': true,
    'Sell and pay bills': true,
  };

  PayjoinSwitchData _row(String label) => (
    label: label,
    enabled: values[label] ?? false,
    onChanged: (value) => setState(() => values[label] = value),
  );

  @override
  Widget build(BuildContext context) => PayjoinSettingsView(
    title: 'Payjoin',
    usersTitle: 'With other users',
    exchangeTitle: 'With the Bull Bitcoin exchange',
    users: [_row('Send'), _row('Receive')],
    exchange: [_row('Buy'), _row('Sell and pay bills')],
    disclaimerLabel: 'Payjoin disclaimer',
    onDisclaimer: () => BullSnackBar.show(
      context,
      message: 'The app displays the Payjoin disclaimer here.',
    ),
    advancedLabel: 'Advanced Payjoin Settings',
    onAdvanced: values.values.any((value) => value)
        ? () => AtlasLink.open(context, 'settings-payjoin-advanced')
        : null,
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
  );
}
