import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show FocusScope, StatefulBuilder;

class SendReplaceByFeeFrame extends StatefulWidget {
  const SendReplaceByFeeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<SendReplaceByFeeFrame> createState() => _SendReplaceByFeeFrameState();
}

class _SendReplaceByFeeFrameState extends State<SendReplaceByFeeFrame> {
  bool _fastest = false;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, setPageState) => ReplaceByFeePage(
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
            setPageState(() => _fastest = true);
          },
          customFee: null,
          customFeeData: (
            title: 'Custom fee',
            label: 'Fee rate',
            hint: 'Enter relative fee in sats/vB',
            suffix: 'sat/vB',
            initialValue: '3',
            selected: !_fastest,
            onTap: () => setPageState(() => _fastest = false),
            onChanged: (_) => setPageState(() => _fastest = false),
          ),
        ),
      ),
    ),
  );
}
