import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullStatusTone;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountInfoPage;
import 'package:material_ui/material_ui.dart';

class ExchangeAccountInfoFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAccountInfoFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeAccountInfoPage(
      title: 'Account information',
      retryLabel: 'Retry',
      copyLabel: 'Copy',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),
      fields: [
        (label: 'User number', value: '•••• 0042', tone: null, onCopy: () {}),
        (
          label: 'Verification level',
          value: 'Light verification',
          tone: BullStatusTone.warning,
          onCopy: null,
        ),
        (
          label: 'Email',
          value: 'demo@example.invalid',
          tone: null,
          onCopy: null,
        ),
        (label: 'First name', value: 'Demo', tone: null, onCopy: null),
        (label: 'Last name', value: 'Account', tone: null, onCopy: null),
      ],
    ),
  );
}
