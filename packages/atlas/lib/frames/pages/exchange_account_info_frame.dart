import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountInfoPage, ExchangeVerificationLevel;
import 'package:material_ui/material_ui.dart';

class ExchangeAccountInfoFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAccountInfoFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeAccountInfoPage(
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),
      onCopy: () {},
      info: (
        userNumber: '•••• 0042',
        verification: ExchangeVerificationLevel.light,
        email: 'demo@example.invalid',
        firstName: 'Demo',
        lastName: 'Account',
      ),
    ),
  );
}
