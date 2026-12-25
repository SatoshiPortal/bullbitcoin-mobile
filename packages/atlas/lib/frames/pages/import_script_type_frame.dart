import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportScriptTypePage;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show ScriptType;

class ImportScriptTypeFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportScriptTypeFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final selected = switch (variant) {
        'nested-segwit' => ScriptType.bip49,
        'legacy' => ScriptType.bip44,
        _ => ScriptType.bip84,
      };
      return ImportScriptTypePage(
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
        onContinue: () =>
            AtlasLink.follow(context, AtlasNavigationAction.finishImport),
        scripts: [
          for (final (type, target, satoshis, transactions) in const [
            (ScriptType.bip84, 'segwit', 120000, 3),
            (ScriptType.bip49, 'nested-segwit', 0, 0),
            (ScriptType.bip44, 'legacy', 0, 0),
          ])
            (
              type: type,
              balance: (
                satoshis: BigInt.from(satoshis),
                transactions: transactions,
              ),
              issue: null,
              isLoading: false,
              isSelected: selected == type,
              onSelect: () =>
                  AtlasFixtureVariants.select(context, entry.id, target),
              onRetry: null,
            ),
        ],
      );
    },
  );
}
