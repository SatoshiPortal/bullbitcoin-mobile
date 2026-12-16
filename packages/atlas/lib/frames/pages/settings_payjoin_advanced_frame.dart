import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SettingsPayjoinAdvancedFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsPayjoinAdvancedFrame({required this.entry, super.key});

  @override
  State<SettingsPayjoinAdvancedFrame> createState() =>
      _SettingsPayjoinAdvancedFrameState();
}

class _SettingsPayjoinAdvancedFrameState
    extends State<SettingsPayjoinAdvancedFrame> {
  String minimum = '10000';
  String expiry = '30';
  String? minimumError;
  String? expiryError;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => PayjoinAdvancedPage(
        title: 'Advanced Payjoin Settings',
        doneLabel: 'Done',
        minimum: (
          title: 'Minimum amount',
          description: 'Payjoin is declined below this amount, and the payment is received normally instead.',
          value: minimum,
          suffix: 'sats',
          error: minimumError,
          onChanged: (value) => setPageState(() {
            minimum = value;
            final parsed = int.tryParse(value);
            minimumError = value.isEmpty
                ? null
                : (parsed == null || parsed < 1000 || parsed > 100000000)
                ? 'Must be between 1000 and 100000000 sats'
                : null;
          }),
        ),
        expiry: (
          title: 'Session expiry',
          description: 'How long a payjoin session stays open before falling back to a normal payment.',
          value: expiry,
          suffix: 'min',
          error: expiryError,
          onChanged: (value) => setPageState(() {
            expiry = value;
            final parsed = int.tryParse(value);
            expiryError = value.isEmpty
                ? null
                : (parsed == null || parsed < 1 || parsed > 1440)
                ? 'Must be between 1 and 1440 minutes'
                : null;
          }),
        ),
        serversTitle: 'Servers',
        servers: const [
          'https://payjoin.example/ohttp-relay-1',
          'https://payjoin.example/ohttp-relay-2',
          'https://directory.example/pj-1',
          'https://directory.example/pj-2',
        ],
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      ),
    ),
  );
}
