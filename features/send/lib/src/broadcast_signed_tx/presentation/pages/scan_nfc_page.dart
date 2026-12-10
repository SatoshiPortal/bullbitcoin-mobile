import 'package:bull_ui/pages.dart';
import 'package:send/src/send_localizations.dart';
import 'package:scanning/scanning.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class ScanNfcPage extends StatelessWidget {
  const ScanNfcPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BroadcastScanNfcView(
      title: context.loc.broadcastSignedTxNfcTitle,
      onBack: () => context.pop(),
      scanner: BlocBuilder<BroadcastSignedTxCubit, BroadcastSignedTxState>(
        builder: (context, state) {
          final cubit = context.read<BroadcastSignedTxCubit>();
          return NfcScannerWidget(onScanned: cubit.onNfcScanned);
        },
      ),
    );
  }
}
