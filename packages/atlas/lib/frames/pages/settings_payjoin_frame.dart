import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_payjoin_demo.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:settings_pages/settings_pages.dart'
    show PayjoinSettingsPage, PayjoinSwitchData;
import 'package:material_ui/material_ui.dart';

class SettingsPayjoinFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsPayjoinFrame({required this.entry, super.key});

  @override
  State<SettingsPayjoinFrame> createState() => _SettingsPayjoinFrameState();
}

class _SettingsPayjoinFrameState extends State<SettingsPayjoinFrame> {
  final values = <String, bool>{
    'Send': true,
    'Buy': true,
    'Sell and pay bills': true,
  };

  PayjoinSwitchData _row(String label, StateSetter setPageState) => (
    label: label,
    enabled: values[label] ?? false,
    onChanged: (value) => setPageState(() => values[label] = value),
  );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        final payjoin = AtlasPayjoinScope.of(context);
        return PayjoinSettingsPage(
          title: 'Payjoin',
          usersTitle: 'With other users',
          exchangeTitle: 'With the Bull Bitcoin exchange',
          users: [
            _row('Send', setPageState),
            (
              label: 'Receive',
              enabled: payjoin.receiveEnabled,
              onChanged: (value) => payjoin.setReceiveEnabled(context, value),
            ),
          ],
          exchange: [
            _row('Buy', setPageState),
            _row('Sell and pay bills', setPageState),
          ],
          disclaimerLabel: 'Payjoin disclaimer',
          onDisclaimer: () => AtlasPayjoinDemo.showDisclaimer(context),
          advancedLabel: 'Advanced Payjoin Settings',
          onAdvanced:
              payjoin.receiveEnabled || values.values.any((value) => value)
              ? () => AtlasLink.open(context, 'settings-payjoin-advanced')
              : null,
          onBack: () =>
              AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        );
      },
    ),
  );
}
