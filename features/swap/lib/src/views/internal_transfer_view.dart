import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, BitcoinUnit;
import 'package:primitives/primitives.dart' show Network, NetworkEnv;
import 'package:spend/legacy_exceptions.dart';

import '../presentation/swap_failure_l10n.dart';
import '../swap_l10n.dart';

import 'package:swap_feature/src/domain/entities/internal_transfer.dart';
import 'package:swap_feature/src/presentation/internal_ark_transfer_cubit.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';
import 'package:swap_feature/src/widgets/internal_transfer_form.dart';

import 'swap_view.dart';

class InternalTransferView extends StatefulWidget {
  final InternalArkTransferCubit Function() createArkCubit;
  final bool hasPresets;
  final bool review;

  const InternalTransferView({
    super.key,
    required this.createArkCubit,
    this.hasPresets = false,
    this.review = false,
  });
  @override
  State<InternalTransferView> createState() => _InternalTransferViewState();
}

class _InternalTransferViewState extends State<InternalTransferView> {
  late final InternalArkTransferCubit _ark;
  bool _legacy = false;
  bool _confirmOpened = false;
  bool _exited = false;

  @override
  void initState() {
    super.initState();
    _ark = widget.createArkCubit()..load();
  }

  @override
  void dispose() {
    _ark.close();
    super.dispose();
  }

  BitcoinNetwork _network(Network network) => switch (network.env) {
    NetworkEnv.regtest => BitcoinNetwork.regtest,
    NetworkEnv.testnet => BitcoinNetwork.testnet,
    NetworkEnv.mainnet => BitcoinNetwork.mainnet,
    NetworkEnv.signet => BitcoinNetwork.signet,
  };

  String _reviewFailureText(BuildContext context, TransferState state) {
    final copy = context.swapCopyForLocale;
    final swapFailure = state.swapFailure ?? state.startError;
    if (swapFailure != null) return swapFailure.toTranslated(context);
    final creationError = state.swapCreationException;
    if (creationError != null) {
      return creationError is InsufficientFundsSwapException
          ? copy.swapInsufficientFunds
          : copy.sendErrorSwapCreationFailed;
    }
    if (state.consolidationRequired) return copy.consolidationRequiredTitle;
    final limits = state.swapLimits;
    return switch (state.amountValidationError) {
      AmountValidationError.minimum when limits != null =>
        copy.swapErrorAmountBelowMinimum('${limits.min}'),
      AmountValidationError.maximum when limits != null =>
        copy.swapErrorAmountAboveMaximum('${limits.max}'),
      _ => copy.sendErrorSwapCreationFailed,
    };
  }

  Widget _reviewBody() => BlocListener<TransferBloc, TransferState>(
    listenWhen: (previous, current) =>
        !_exited &&
        !_confirmOpened &&
        (current.signedPsbt.isNotEmpty ||
            current.startError != null ||
            current.swapFailure != null ||
            current.swapCreationException != null ||
            current.consolidationRequired ||
            ((previous.isStarting ||
                    previous.isCreatingSwap ||
                    previous.autoReview) &&
                !current.isStarting &&
                !current.isCreatingSwap &&
                !current.autoReview &&
                current.signedPsbt.isEmpty)),
    listener: (context, state) {
      if (state.signedPsbt.isNotEmpty) {
        _confirmOpened = true;
        return;
      }
      _exited = true;
      final overlay = Overlay.of(context, rootOverlay: true);
      final message = _reviewFailureText(context, state);
      if (context.canPop()) context.pop();
      BullSnackBar.showOnOverlay(overlay, message: message);
    },
    child: const BullScaffold(body: Center(child: BullShimmerLine())),
  );

  @override
  Widget build(
    BuildContext context,
  ) => BlocConsumer<InternalArkTransferCubit, InternalArkTransferState>(
    bloc: _ark,
    listener: (context, state) async {
      final handoff = state.handoff;
      if (handoff == null) return;
      await context.push(handoff.path, extra: handoff.entry);
      if (mounted) _ark.returned();
    },
    builder: (context, arkState) {
      if (widget.review) return _reviewBody();
      final ark = arkState.context;
      if (_legacy || (ark == null && !arkState.busy)) return const SwapView();
      if (ark == null) {
        return const BullScaffold(body: Center(child: BullShimmerLine()));
      }
      return BlocBuilder<TransferBloc, TransferState>(
        builder: (context, state) {
          if (state.isStarting ||
              (widget.hasPresets &&
                  state.wallets.isEmpty &&
                  state.startError == null)) {
            return const BullScaffold(body: Center(child: BullShimmerLine()));
          }
          if (state.presetsApplied) return const SwapView();
          return InternalTransferForm(
            wallets: [
              for (final wallet in state.wallets)
                TransferWallet(
                  id: wallet.id,
                  label: wallet.swapWalletLabel(context),
                  kind: wallet.isLiquid
                      ? TransferWalletKind.liquid
                      : TransferWalletKind.bitcoin,
                  network: _network(wallet.network),
                  balance: wallet.balanceSat,
                  canSend: state.sendingOff ? wallet.isSource : wallet.canSend,
                  isDestination: wallet.isDestination,
                  isSource: wallet.isSource,
                  canReceive:
                      !(state.receivingOff &&
                          wallet.isBitcoin &&
                          !wallet.isDestination),
                ),
            ],
            restrictSourcesToSendable: state.sendingOff,
            ark: ark,
            busy: arkState.busy,
            failure: arkState.failure,
            onEdit: _ark.edit,
            onExternal: () {
              context.read<TransferBloc>().add(
                const TransferEvent.sendToExternalToggled(true),
              );
              setState(() => _legacy = true);
            },
            onContinue: (transfer) {
              if (transfer.usesArk) {
                _ark.review(transfer);
                return;
              }
              final from = state.wallets
                  .where((w) => w.id == transfer.from.id)
                  .firstOrNull;
              final to = state.wallets
                  .where((w) => w.id == transfer.to.id)
                  .firstOrNull;
              if (from == null || to == null) return;
              final bloc = context.read<TransferBloc>();
              bloc.add(
                TransferEvent.walletsChanged(fromWallet: from, toWallet: to),
              );
              final amount = transfer.amount;
              if (amount == null) return;
              bloc.add(
                TransferEvent.amountChanged(
                  state.bitcoinUnit == BitcoinUnit.sats
                      ? amount.toString()
                      : (amount.toDouble() / 100000000).toStringAsFixed(8),
                ),
              );
              setState(() => _legacy = true);
            },
          );
        },
      );
    },
  );
}
