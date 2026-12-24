import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_pin_field.dart';
import 'package:access_pages/access_pages.dart'
    show PinEntryPage, PinEntryStep, PinSettingsPage;
import 'package:material_ui/material_ui.dart';

class PinSettingsFrame extends StatelessWidget {
  const PinSettingsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      void select(String value) =>
          AtlasFixtureVariants.select(context, entry.id, value);
      final step = switch (variant) {
        'choose' => PinEntryStep.choose,
        'confirm' || 'mismatch' => PinEntryStep.confirm,
        _ => null,
      };
      if (step == null) {
        return PinSettingsPage(
          isPinSet: variant == 'configured',
          backupRequired: variant == 'backup-required',
          onBack: () => AtlasLink.back(context),
          onEdit: variant == 'backup-required' ? null : () => select('choose'),
          onRemove: variant == 'configured' ? () => select('unset') : null,
          onBackUp: () => AtlasLink.open(context, 'backup-options'),
        );
      }
      return PinEntryPage(
        key: ValueKey(step),
        step: step,
        showMismatch: variant == 'mismatch',
        pinField: AtlasPinField(
          step: step,
          filled: true,
          onToggleObscure: () {},
        ),
        onBack: () => select('unset'),
        onDigit: (_) {},
        onBackspace: () {},
        onSubmit: () =>
            select(step == PinEntryStep.choose ? 'confirm' : 'configured'),
      );
    },
  );
}
