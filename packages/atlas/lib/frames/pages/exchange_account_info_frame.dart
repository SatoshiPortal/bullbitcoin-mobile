import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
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
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-settings'),
      fields: [
        (label: 'User number', value: '•••• 0042', onCopy: () {}),
        (
          label: 'Verification level',
          value: 'Light verification',
          onCopy: null,
        ),
        (label: 'Email', value: 'demo@example.invalid', onCopy: null),
        (label: 'First name', value: 'Demo', onCopy: null),
        (label: 'Last name', value: 'Account', onCopy: null),
      ],
    ),
  );
}
