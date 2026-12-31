import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:send_pages/send_pages.dart'
    show ConsolidationPage, ConsolidationPageStatus;

class SendConsolidationFrame extends StatelessWidget {
  const SendConsolidationFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': 'demo-liquid'},
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final status = switch (variant) {
        'broadcasting' => ConsolidationPageStatus.broadcasting,
        'failure' => ConsolidationPageStatus.failed,
        'success' => ConsolidationPageStatus.success,
        _ => ConsolidationPageStatus.review,
      };
      return ConsolidationPage(
        status: status,
        review: variant == 'success' || variant == 'unavailable'
            ? null
            : (
                amountSat: 612000,
                feeSat: variant == 'unknown-fee' || variant == 'failure'
                    ? null
                    : 960,
                outputs: 300,
                transactions: 2,
              ),
        onBack: () => Navigator.of(context).maybePop(),
        onSubmit:
            status == ConsolidationPageStatus.review ||
                status == ConsolidationPageStatus.failed
            ? () {}
            : null,
      );
    },
  );
}
