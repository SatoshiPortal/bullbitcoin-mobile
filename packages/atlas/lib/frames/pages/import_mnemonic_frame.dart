import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullText, BullThemeX, Gap;
import 'package:material_ui/material_ui.dart';

class ImportMnemonicFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ImportMnemonicFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _MnemonicFixture(),
  );
}

class _MnemonicFixture extends StatelessWidget {
  const _MnemonicFixture();

  @override
  Widget build(BuildContext context) => ImportMnemonicPage(
    title: 'Import Mnemonic',
    isLoading: false,
    onBack: () => AtlasLink.back(context, fallbackEntryId: 'import-home'),
    entry: Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              const BullText('Recovery phrase entry is disabled in the atlas.'),
              const Gap(14),
              ExcludeSemantics(
                child: Row(
                  spacing: 16,
                  children: [
                    for (final start in [1, 7])
                      Expanded(
                        child: Column(
                          spacing: 8,
                          children: [
                            for (var index = start; index < start + 6; index++)
                              Container(
                                alignment: Alignment.centerLeft,
                                height: 48,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: context.bull.border,
                                  ),
                                ),
                                child: BullText('$index'),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: BullButton.primary(
              label: 'Continue',
              onPressed: () => AtlasLink.open(context, 'import-script-type'),
            ),
          ),
        ),
      ],
    ),
  );
}
