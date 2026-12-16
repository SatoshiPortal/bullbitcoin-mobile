import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show StateSetter, StatefulBuilder;

class SettingsPayjoinFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SettingsPayjoinFrame({required this.entry, super.key});

  @override
  State<SettingsPayjoinFrame> createState() => _SettingsPayjoinFrameState();
}

class _SettingsPayjoinFrameState extends State<SettingsPayjoinFrame> {
  final values = <String, bool>{
    'Send': true,
    'Receive': false,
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
      builder: (context, setPageState) => PayjoinSettingsPage(
        title: 'Payjoin',
        usersTitle: 'With other users',
        exchangeTitle: 'With the Bull Bitcoin exchange',
        users: [_row('Send', setPageState), _row('Receive', setPageState)],
        exchange: [
          _row('Buy', setPageState),
          _row('Sell and pay bills', setPageState),
        ],
        disclaimerLabel: 'Payjoin disclaimer',
        onDisclaimer: () => BullDialog.show<bool>(
          context: context,
          isDismissible: false,
          builder: (dialogContext) => PayjoinDisclaimerContent(
            title: 'Payjoin disclaimer',
            privacyGainExplanation: 'Payjoin is a major privacy gain against blockchain analysis: it breaks the assumption that every input in a transaction belongs to the same person. The trade-off is a risk: accepting a payjoin reveals one of your UTXOs to your counterparty.',
            directoryLeakExplanation: 'If your counterparty uses an older payjoin version (v1) rather than the current one (v2), that same UTXO may also be revealed to the payjoin directory — a third-party relay used to coordinate the payjoin.',
            okLabel: 'OK',
            onAccept: () => Navigator.of(dialogContext).pop(true),
          ),
        ),
        advancedLabel: 'Advanced Payjoin Settings',
        onAdvanced: values.values.any((value) => value)
            ? () => AtlasLink.open(context, 'settings-payjoin-advanced')
            : null,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      ),
    ),
  );
}
