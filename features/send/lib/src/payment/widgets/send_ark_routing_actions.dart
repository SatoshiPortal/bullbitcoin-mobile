import 'package:ark_pages/ark_pages.dart' show arkLocalizationsOf;
import 'package:bull_ark/ark_ui.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../presentation/bloc/send_cubit.dart';
import '../presentation/bloc/send_state.dart';
import '../presentation/send_ark_cubit.dart';

/// The Ark entries of an Ark recipient, in place of the page's own action.
class SendArkRoutingActions extends StatelessWidget {
  final Widget fallback;
  const SendArkRoutingActions({super.key, required this.fallback});

  @override
  Widget build(BuildContext context) => SendArkRouting(
    builder: (context, state) => switch (state) {
      SendArkReady(:final request) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final account in request.accounts)
            ArkSendEntryButton(
              account: account,
              onPressed: () => ArkNavigation.send(
                context,
                account,
                destination: request.destination,
              ),
            ),
        ],
      ),
      SendArkUnavailable() => const SendArkUnavailableNotice(),
      SendArkLoading() => BullText(
        arkLocalizationsOf(context).loading,
        style: null,
      ),
      SendArkHidden() => fallback,
    },
  );
}

class SendArkUnavailableNotice extends StatelessWidget {
  const SendArkUnavailableNotice({super.key});

  @override
  Widget build(BuildContext context) => BullInfoBar(
    message: arkLocalizationsOf(context).nativeUnavailable,
    tone: BullInfoTone.warning,
  );
}

/// Follows the recipient of the Send around it and says whether Ark pays it.
class SendArkRouting extends StatefulWidget {
  final Widget Function(BuildContext context, SendArkState ark) builder;
  const SendArkRouting({super.key, required this.builder});
  @override
  State<SendArkRouting> createState() => _SendArkRoutingState();
}

class _SendArkRoutingState extends State<SendArkRouting> {
  SendArkCubit? _ark;
  @override
  void initState() {
    super.initState();
    _ark = context.read<SendArkCubit?>();
    _resolve(context.read<SendCubit>().state);
  }

  void _resolve(SendState state) {
    _ark?.resolve(
      input: state.recipientDrafts.isEmpty
          ? state.copiedRawPaymentRequest
          : state.recipientDrafts.first.address,
      // No wallet is chosen yet on the recipient step.
      network:
          state.selectedWallet?.network ?? state.wallets.firstOrNull?.network,
      coinControl:
          state.usesSelectedInputsOnly || state.selectedUtxos.isNotEmpty,
      sweep: state.isSweep,
      silentPayments: context.read<SendCubit>().isSpMode,
      multipleRecipients: state.hasMultipleRecipients,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ark = _ark;
    if (ark == null) return widget.builder(context, const SendArkHidden());
    return BlocListener<SendCubit, SendState>(
      listenWhen: (previous, current) =>
          previous.recipientDrafts != current.recipientDrafts ||
          previous.copiedRawPaymentRequest != current.copiedRawPaymentRequest ||
          previous.selectedWallet != current.selectedWallet ||
          previous.wallets != current.wallets ||
          previous.selectedUtxos != current.selectedUtxos ||
          previous.selectedInputOutpoints != current.selectedInputOutpoints ||
          previous.sweepOutpoints != current.sweepOutpoints,
      listener: (_, state) => _resolve(state),
      child: BlocBuilder<SendArkCubit, SendArkState>(
        bloc: ark,
        builder: widget.builder,
      ),
    );
  }
}
