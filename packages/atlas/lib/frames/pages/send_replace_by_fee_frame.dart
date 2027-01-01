import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:send_pages/send_pages.dart'
    show ReplaceByFeePage, ReplaceByFeeRateWarning;

class SendReplaceByFeeFrame extends StatelessWidget {
  const SendReplaceByFeeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final fastest = variant == 'fastest';
      final belowFloor = variant == 'below-floor';
      final preview = belowFloor
          ? (satPerVbyte: 2.5, warning: ReplaceByFeeRateWarning.belowFloor)
          : (satPerVbyte: variant == 'custom' ? 5.0 : 3.02, warning: null);
      return ReplaceByFeePage(
        key: ValueKey(variant),
        originalSatPerVbyte: 2.0,
        onBack: () => AtlasLink.back(context),
        loading: false,
        onBroadcast: belowFloor ? null : () {},
        options: (
          fastestSatPerVbyte: 8.5,
          fastestSelected: fastest,
          onSelectFastest: () {},
          customFee: (
            initialValue: switch (variant) {
              'below-floor' => '2.5',
              'custom' => '5',
              _ => '3.02',
            },
            minimumRate: '3.02',
            selected: !fastest,
            focusNode: null,
            previewFor: (_) => preview,
            onChanged: (_) {},
          ),
        ),
      );
    },
  );
}
