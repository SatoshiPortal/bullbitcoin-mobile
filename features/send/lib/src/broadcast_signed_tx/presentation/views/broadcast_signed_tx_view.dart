import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:gif/gif.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scanning/scanning.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_failure_l10n.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_state.dart';
import 'package:send/src/broadcast_signed_tx/presentation/transaction_review_cubit.dart';
import 'package:send/src/broadcast_signed_tx/router.dart';
import 'package:send/src/broadcast_signed_tx/transaction_review_view.dart';
import 'package:send/src/send_localizations.dart';
import 'package:sync/sync.dart' show BitcoinTx;

class BroadcastSignedTxView extends StatelessWidget {
  const BroadcastSignedTxView({
    super.key,
    required this.createReview,
    required this.onDone,
    required this.successImage,
  });

  final TransactionReviewCubit Function() createReview;
  final void Function(BuildContext) onDone;
  final ImageProvider successImage;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<BroadcastSignedTxCubit, BroadcastSignedTxState>(
      builder: (context, state) {
        final cubit = context.read<BroadcastSignedTxCubit>();
        final loc = context.loc;
        final transaction = state.transaction;
        final forSend = state.unsignedPsbt != null;

        return BroadcastSignedTxPage(
          title: loc.broadcastSignedTxPageTitle,
          pasteHint: loc.broadcastSignedTxPasteHint,
          cameraLabel: loc.broadcastSignedTxCameraButton,
          nfcLabel: loc.broadcastSignedTxNfcButton,
          pushTxLabel: loc.broadcastSignedTxPushTxButton,
          broadcastLabel: forSend
              ? loc.continueButton
              : loc.broadcastSignedTxBroadcast,
          doneLabel: loc.broadcastSignedTxDoneButton,
          onBack: () => context.pop(),
          onPaste: cubit.tryParseTransaction,
          onCamera: () {
            cubit.resetState();
            context.pushNamed(BroadcastSignedTxRoute.broadcastScanQr.name);
          },
          onNfc: () => NfcBottomSheet.showReadNfc(
            context: context,
            title: loc.broadcastSignedTxColdcardNfcSheetTitle,
            onDataReceived: (payload) => cubit.onQrScanned(payload),
          ),
          onScanPushTx: () =>
              context.pushNamed(BroadcastSignedTxRoute.broadcastScanNfc.name),
          onDone: () => onDone(context),
          error: state.failure?.toTranslated(context),
          review: transaction != null && !state.isBroadcasted
              ? BlocProvider(
                  create: (_) => createReview(),
                  child: _TransactionReviewSection(bitcoinTx: transaction.tx),
                )
              : null,
          success: state.isBroadcasted
              ? Gif(
                  image: successImage,
                  autostart: Autostart.once,
                  height: 200,
                  width: 200,
                )
              : null,
          showPushTx: state.pushTxUri != null && !forSend,
          broadcastingLabel: state.isBroadcasting ? loc.sendSending : null,
          onSharePushTx: state.isBroadcasting ? null : cubit.pushTxUri,
          onBroadcast: state.isBroadcasting
              ? null
              : forSend
              ? () async {
                  final signed = await cubit.signedForSend();
                  if (signed != null && context.mounted) context.pop(signed);
                }
              : cubit.broadcastTransaction,
        );
      },
    );
  }
}

class _TransactionReviewSection extends StatefulWidget {
  const _TransactionReviewSection({required this.bitcoinTx});

  final BitcoinTx bitcoinTx;

  @override
  State<_TransactionReviewSection> createState() =>
      _TransactionReviewSectionState();
}

class _TransactionReviewSectionState extends State<_TransactionReviewSection> {
  @override
  void initState() {
    super.initState();
    context.read<TransactionReviewCubit>().loadFromBitcoinTx(
      widget.bitcoinTx,
      network: context.read<BroadcastSignedTxCubit>().capturedNetwork,
    );
  }

  @override
  Widget build(BuildContext context) => const TransactionReviewView();
}
