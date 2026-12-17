import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/send_replacement_demo.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SendReplaceByFeeFrame extends StatefulWidget {
  const SendReplaceByFeeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<SendReplaceByFeeFrame> createState() => _SendReplaceByFeeFrameState();
}

class _SendReplaceByFeeFrameState extends State<SendReplaceByFeeFrame> {
  final _demo = SendReplacementDemo();

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) {
        return ReplaceByFeePage(
          title: 'Replace-by-fee',
          doneLabel: 'Done',
          backLabel: 'Back',
          originalTitle: 'Original transaction',
          originalRate: SendReplacementDemo.originalRate,
          broadcastLabel: 'Broadcast',
          onBack: () => AtlasLink.back(context),
          loading: false,
          error: _demo.error,
          onBroadcast: () => setPageState(_demo.previewBroadcast),
          options: _demo.options(setPageState),
        );
      },
    ),
  );
}
