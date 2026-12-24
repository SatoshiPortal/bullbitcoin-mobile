import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:fees_pages/fees_pages.dart' show FeeSourceOption, FeeSourcePage;
import 'package:material_ui/material_ui.dart';

class ToolsFeeSourceFrame extends StatelessWidget {
  const ToolsFeeSourceFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final session = AtlasWalletScope.of(context);
      return FeeSourcePage(
        onBack: () => AtlasLink.back(context),
        busy: false,
        failure: null,
        options: [
          (
            option: FeeSourceOption.mempool,
            selected: !session.electrumFees,
            onTap: () => session.electrumFees = false,
          ),
          (
            option: FeeSourceOption.electrum,
            selected: session.electrumFees,
            onTap: () => session.electrumFees = true,
          ),
        ],
      );
    },
  );
}
