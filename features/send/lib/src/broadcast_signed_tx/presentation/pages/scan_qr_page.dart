import 'package:bull_ui/pages.dart';
import 'package:scanning/scanning.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_state.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:go_router/go_router.dart';

class ScanQrPage extends StatelessWidget {
  const ScanQrPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BroadcastSignedTxCubit, BroadcastSignedTxState>(
      builder: (context, state) {
        final cubit = context.read<BroadcastSignedTxCubit>();
        final parts = state.bbqr.parts;
        final options = state.bbqr.options;

        return BroadcastScanQrPage(
          scanner: QrScannerWidget(
            onScanned: cubit.onQrScanned,
            resolution: ResolutionPreset.high,
            // If scanning BBQR, reduce the delay.
            scanDelay: parts.isNotEmpty
                ? const Duration(milliseconds: 50)
                : const Duration(milliseconds: 100),
          ),
          closeIcon: CupertinoIcons.xmark_circle,
          closeLabel: MaterialLocalizations.of(context).closeButtonTooltip,
          onClose: () => context.pop(),
          progress: parts.isNotEmpty && options != null
              ? '${parts.length} / ${options.total}'
              : null,
        );
      },
    );
  }
}
