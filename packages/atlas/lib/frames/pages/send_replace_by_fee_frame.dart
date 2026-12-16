import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SendReplaceByFeeFrame extends StatefulWidget {
  const SendReplaceByFeeFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<SendReplaceByFeeFrame> createState() => _SendReplaceByFeeFrameState();
}

class _SendReplaceByFeeFrameState extends State<SendReplaceByFeeFrame> {
  bool _fastest = false;
  String _customRate = '3';
  bool _invalid = false;
  String? _error;

  bool _clearsRelay(String input) {
    final rate = double.tryParse(input);
    return rate != null && (rate * 250).isFinite && (rate * 250).round() >= 25;
  }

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
          originalRate: 'Fee Rate: 2.0 sat/vbyte',
          broadcastLabel: 'Broadcast',
          onBack: () => AtlasLink.back(context),
          loading: false,
          error: _error,
          onBroadcast: () {
            if (_invalid ||
                (!_fastest && (double.tryParse(_customRate) ?? 0) < 3)) {
              setPageState(
                () => _error = 'You need to increase the fee rate by at least 1 sat/vbyte compared to the original transaction',
              );
              return;
            }
            context.go(AtlasLink.locationOf('home-wallet'));
          },
          options: (
            fastestTitle: 'Fastest',
            fastestDescription: 'Estimated delivery ~ 10 minutes',
            fastestRate: 'Fee Rate: 8.5 sat/vbyte',
            fastestSelected: _fastest,
            onSelectFastest: () => setPageState(() {
              _fastest = true;
              _invalid = false;
              _error = null;
            }),
            customFee: (
              title: 'Custom fee',
              hint: 'Enter relative fee in sats/vB',
              suffix: 'sat/vB',
              initialValue: _customRate,
              selected: !_fastest,
              focusNode: null,
              previewRateFor: (input) {
                final rate = double.tryParse(input);
                return rate == null || !(rate * 250).isFinite
                    ? null
                    : '${(rate * 250).round() / 250} sat/vB';
              },
              warningFor: (input) {
                final rate = double.tryParse(input);
                if (rate == null || !rate.isFinite) return null;
                if (!_clearsRelay(input)) {
                  return (
                    message: 'Fee rate must be at least 0.1 sat/vB.',
                    belowFloor: true,
                  );
                }
                return rate < 1
                    ? (
                        message: 'Sub-1 sat/vB transactions may take longer to confirm and may not propagate to all nodes.',
                        belowFloor: false,
                      )
                    : null;
              },
              onChanged: (value) => setPageState(() {
                _invalid = !_clearsRelay(value);
                if (!_invalid) {
                  _fastest = false;
                  _error = null;
                }
                _customRate = value;
              }),
            ),
          ),
        );
      },
    ),
  );
}
