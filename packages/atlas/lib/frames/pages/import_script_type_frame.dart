import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ImportScriptTypeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportScriptTypeFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _ScriptTypeFixture(),
  );
}

class _ScriptTypeFixture extends StatefulWidget {
  const _ScriptTypeFixture();

  @override
  State<_ScriptTypeFixture> createState() => _ScriptTypeFixtureState();
}

class _ScriptTypeFixtureState extends State<_ScriptTypeFixture> {
  var _selected = 0;

  @override
  Widget build(BuildContext context) => ImportScriptTypePage(
    title: 'Import Mnemonic',
    description: 'All three wallet types are syncing and their balance and transactions will appear soon. You can wait until sync completes or proceed to import if you are sure which wallet type you wish to import.',
    retryLabel: 'Retry',
    continueLabel: 'Continue',
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    onContinue: () => AtlasLink.open(context, 'home-wallet'),
    scripts: [
      for (final (index, title) in [
        'Segwit',
        'Nested Segwit',
        'Legacy',
      ].indexed)
        (
          title: title,
          summary: index == 0
              ? const ['Balance: 125000', 'Transactions: 3']
              : const ['Balance: 0', 'Transactions: 0'],
          isLoading: false,
          isSelected: _selected == index,
          onSelect: () => setState(() => _selected = index),
          onRetry: null,
        ),
    ],
  );
}
