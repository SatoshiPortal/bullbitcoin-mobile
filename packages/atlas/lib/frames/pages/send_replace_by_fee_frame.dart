import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SendReplaceByFeeFrame extends StatelessWidget {
  const SendReplaceByFeeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (_) => const _ReplaceByFeeFixture(),
  );
}

class _ReplaceByFeeFixture extends StatefulWidget {
  const _ReplaceByFeeFixture();

  @override
  State<_ReplaceByFeeFixture> createState() => _ReplaceByFeeFixtureState();
}

class _ReplaceByFeeFixtureState extends State<_ReplaceByFeeFixture> {
  bool _fastest = false;

  @override
  Widget build(BuildContext context) => ReplaceByFeePage(
    title: 'Replace-by-fee',
    doneLabel: 'Done',
    backLabel: 'Back',
    originalTitle: 'Original transaction',
    originalRate: 'Fee Rate: 2.0 sat/vbyte',
    broadcastLabel: 'Broadcast',
    onBack: () => AtlasLink.back(context),
    loading: false,
    // The app submits here and goes home on success, without another review.
    options: (
      fastestTitle: 'Fastest',
      fastestDescription: 'Estimated delivery ~ 10 minutes',
      fastestRate: 'Fee Rate: 8.5 sat/vbyte',
      fastestSelected: _fastest,
      onSelectFastest: () {
        FocusScope.of(context).unfocus();
        setState(() => _fastest = true);
      },
      customFee: Material(
        elevation: _fastest ? 1 : 4,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
        color: context.bull.onSecondary,
        shadowColor: context.bull.secondary,
        clipBehavior: Clip.hardEdge,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    selected: !_fastest,
                    child: Text(
                      'Custom fee',
                      style: context.bullType.subtitle.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.radio_button_checked_outlined,
                    color: _fastest
                        ? context.bull.surface
                        : context.bull.primary,
                  ),
                ],
              ),
              const Gap(8),
              TextFormField(
                initialValue: '3',
                decoration: const InputDecoration(
                  labelText: 'Fee rate',
                  hintText: 'Enter relative fee in sats/vB',
                  suffixText: 'sat/vB',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onTap: () => setState(() => _fastest = false),
                onChanged: (_) => setState(() => _fastest = false),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
