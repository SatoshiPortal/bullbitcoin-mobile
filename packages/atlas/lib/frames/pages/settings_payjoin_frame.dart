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
  bool _receiveConsented = false;

  final values = <String, bool>{
    'Send': true,
    'Receive': false,
    'Buy': true,
    'Sell and pay bills': true,
  };

  PayjoinSwitchData _row(
    BuildContext context,
    String label,
    StateSetter setPageState,
  ) => (
    label: label,
    enabled: values[label] ?? false,
    onChanged: (value) async {
      if (label == 'Receive' && value && !_receiveConsented) {
        if (await _disclaimer(context) != true || !context.mounted) return;
        _receiveConsented = true;
      }
      if (context.mounted) setPageState(() => values[label] = value);
    },
  );

  Future<bool?> _disclaimer(BuildContext context) =>
      PayjoinDisclaimerContent.show(
        context: context,
        title: 'Payjoin disclaimer',
        privacyGainExplanation: 'Payjoin is a major privacy gain against blockchain analysis: it breaks the assumption that every input in a transaction belongs to the same person. The trade-off is a risk: accepting a payjoin reveals one of your UTXOs to your counterparty.',
        directoryLeakExplanation: 'If your counterparty uses an older payjoin version (v1) rather than the current one (v2), that same UTXO may also be revealed to the payjoin directory — a third-party relay used to coordinate the payjoin.',
        okLabel: 'OK',
        onAccept: (context) => Navigator.of(context).pop(true),
      );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => PayjoinSettingsPage(
        title: 'Payjoin',
        usersTitle: 'With other users',
        exchangeTitle: 'With the Bull Bitcoin exchange',
        users: [
          _row(context, 'Send', setPageState),
          _row(context, 'Receive', setPageState),
        ],
        exchange: [
          _row(context, 'Buy', setPageState),
          _row(context, 'Sell and pay bills', setPageState),
        ],
        disclaimerLabel: 'Payjoin disclaimer',
        onDisclaimer: () => _disclaimer(context),
        advancedLabel: 'Advanced Payjoin Settings',
        onAdvanced: values.values.any((value) => value)
            ? () => AtlasLink.open(context, 'settings-payjoin-advanced')
            : null,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      ),
    ),
  );
}
