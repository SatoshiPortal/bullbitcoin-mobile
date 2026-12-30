import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/autoswap_fixture.dart';
import 'package:bull_ui/bull_ui.dart' show BullWalletBadgeKind;
import 'package:swap_pages/swap_pages.dart' show AutoSwapSettingsPage;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

class AutoSwapSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const AutoSwapSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final form = autoswapDemoForm(AtlasFixtureVariants.of(context, entry.id));
      final session = AtlasWalletScope.of(context);
      final typed = session.autoswapTyped;
      void pick(String next) =>
          AtlasFixtureVariants.select(context, entry.id, next);
      // An exact registered entry selects its variant, any other the neutral
      // one of that field, which keeps the typed text. Every other field, the
      // unit and the recipient stay as they are.
      Future<void> edit(AutoswapDemoField field, String input) async {
        final text = field == AutoswapDemoField.ceiling
            ? autoswapFixtureFeeInput(input)
            : input;
        final registered = form.entries[field]?[text];
        final other = form.unrecognized[field];
        if (other == null) return;
        session.typeAutoswap(field.name, text);
        if (field == AutoswapDemoField.ceiling &&
            registered != null &&
            autoswapDemoForm(registered).ceilingLimit != null) {
          pick(other);
          await Future<void>.delayed(const Duration(milliseconds: 500));
          if (!context.mounted ||
              session.autoswapTyped[field.name] != text ||
              AtlasFixtureVariants.latest(context, entry.id) != other) {
            return;
          }
        }
        pick(registered ?? other);
      }

      String shown(AutoswapDemoField field, bool isTyped, String text) =>
          isTyped ? (typed[field.name] ?? '') : text;

      return AutoSwapSettingsPage(
        loading: false,
        ready: true,
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'move-swap-settings'),
        unit: form.btc ? BitcoinUnit.btc : BitcoinUnit.sats,
        onToggleUnit: () => pick(form.toggleUnit),
        targetBalance: (
          value: shown(
            AutoswapDemoField.target,
            form.targetTyped,
            form.targetText,
          ),
          minimumSatsError: form.targetMinimumSats,
          onChanged: (text) => edit(AutoswapDemoField.target, text),
        ),
        triggerBalance: (
          value: shown(
            AutoswapDemoField.trigger,
            form.triggerTyped,
            form.triggerText,
          ),
          tooLowError: form.triggerTooLow,
          onChanged: (text) => edit(AutoswapDemoField.trigger, text),
        ),
        maximumFee: (
          value: shown(
            AutoswapDemoField.ceiling,
            form.ceilingTyped,
            form.ceilingText,
          ),
          maximumPercentError: form.ceilingLimit,
          onChanged: (text) => edit(AutoswapDemoField.ceiling, text),
        ),
        wallet: (
          value: form.reserve ? 'reserve' : 'savings',
          items: const [
            (
              value: 'savings',
              name: 'Secure Bitcoin',
              kind: BullWalletBadgeKind.bitcoin,
            ),
            (
              value: 'reserve',
              name: 'Bitcoin Reserve',
              kind: BullWalletBadgeKind.bitcoin,
            ),
          ],
          onChanged: (value) => pick(
            value == 'reserve' ? form.selectReserve : form.selectSavings,
          ),
        ),
      );
    },
  );
}
