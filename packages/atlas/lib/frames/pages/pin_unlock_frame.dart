import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/viewer/atlas_pin_field.dart';
import 'package:access_pages/access_pages.dart' show PinUnlockPage;
import 'package:material_ui/material_ui.dart';

class PinUnlockFrame extends StatelessWidget {
  const PinUnlockFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final cooldown = variant == 'cooldown';
      final filled = variant == 'ready' || variant == 'revealed';
      void select(String value) =>
          AtlasFixtureVariants.select(context, entry.id, value);
      return PinUnlockPage(
        pinField: AtlasPinField(
          filled: filled,
          obscure: variant != 'revealed',
          onToggleObscure: () {
            if (filled) select(variant == 'revealed' ? 'ready' : 'revealed');
          },
        ),
        cooldownSeconds: cooldown ? 12 : 0,
        failedAttempts: variant == 'incorrect' ? 1 : 0,
        padEnabled: !cooldown,
        canSubmit: filled,
        onDigit: (_) {},
        onBackspace: () => select('empty'),
        onSubmit: () => AtlasLink.open(context, 'home-wallet'),
      );
    },
  );
}
