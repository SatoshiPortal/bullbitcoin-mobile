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
      info: const (
        userNumber: '42042',
        verification: ExchangeVerificationLevel.light,
        email: 'demo@example.invalid',
        firstName: 'Demo',
        lastName: 'Account',
      ),
      loading: false,
      error: null,
      onRetry: null,
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),
    ),
  );
}
