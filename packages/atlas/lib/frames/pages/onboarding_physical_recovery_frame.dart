import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingPhysicalRecoveryPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingPhysicalRecoveryFrame extends StatelessWidget {
  const OnboardingPhysicalRecoveryFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => OnboardingPhysicalRecoveryPage(
      title: 'Recover Wallet',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'start-onboarding'),
      busy: false,
      entryForm: const _RecoveryFormFixture(),
    ),
  );
}

// Blank word slots only: the atlas cannot accept or hold a recovery phrase.
class _RecoveryFormFixture extends StatefulWidget {
  const _RecoveryFormFixture();

  @override
  State<_RecoveryFormFixture> createState() => _RecoveryFormFixtureState();
}

class _RecoveryFormFixtureState extends State<_RecoveryFormFixture> {
  int _wordCount = 12;
  bool _passphrase = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              BullText('Words', role: .caption, color: context.bull.textMuted),
              const Gap(6),
              BullSegmented(
                items: const {'12', '15', '18', '21', '24'},
                initialValue: '$_wordCount',
                onSelected: (value) =>
                    setState(() => _wordCount = int.parse(value)),
                height: kMinInteractiveDimension,
              ),
              const Gap(14),
              _wordSlots(context),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('I have a passphrase'),
                subtitle: Text(
                  _passphrase
                      ? 'Entered below, never shown'
                      : 'Optional extra word (BIP39)',
                ),
                value: _passphrase,
                onChanged: (value) => setState(() => _passphrase = value),
              ),
              if (_passphrase)
                const InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Passphrase',
                    border: OutlineInputBorder(),
                  ),
                  child: SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: BullButton.primary(label: 'Recover', onPressed: () {}),
        ),
      ),
    ],
  );

  Widget _wordSlots(BuildContext context) {
    Widget column(int first, int end) => Column(
      spacing: 8,
      children: [
        for (var index = first; index < end; index++)
          Container(
            width: double.infinity,
            height: 40,
            padding: const EdgeInsets.only(left: 3),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: context.bull.surface,
              border: Border.all(color: context.bull.border),
              borderRadius: BorderRadius.circular(context.bullShapes.input),
            ),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.bull.onSurface,
                borderRadius: BorderRadius.circular(context.bullShapes.badge),
              ),
              child: BullText(
                '${index + 1}'.padLeft(2, '0'),
                role: .body,
                fontWeight: .w700,
                color: context.bull.surface,
              ),
            ),
          ),
      ],
    );

    return ExcludeSemantics(
      child: Row(
        crossAxisAlignment: .start,
        spacing: 16,
        children: [
          Expanded(child: column(0, _wordCount ~/ 2)),
          Expanded(child: column(_wordCount ~/ 2, _wordCount)),
        ],
      ),
    );
  }
}
