import 'dart:async';

import 'package:bull_ui/bull_ui.dart' show BullShareIdentifier, BullSnackBar;
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_cubit.dart';

class SpReceiveView extends StatelessWidget {
  const SpReceiveView({super.key, this.shareIdentifier});

  /// The app's share sheet; without it the screen offers Copy only.
  final BullShareIdentifier? shareIdentifier;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<SpCubit>();
    final state = cubit.state;
    final loc = context.silentLoc;
    final share = shareIdentifier;
    return SpReceivePage(
      reusableAddress: state.spAddress,
      taprootAddress: state.taprootReceiveAddress,
      isLoading: state.isLoading,
      onGenerate: state.isGeneratingAddress
          ? null
          : cubit.generateTaprootAddress,
      onClose: () => context.pop(),
      onShare: share == null
          ? null
          : (address) => unawaited(
              share(context, address).then((result) {
                if (result is Err && context.mounted) {
                  BullSnackBar.show(
                    context,
                    message: loc.oopsSomethingWentWrong,
                  );
                }
              }),
            ),
      copy: (
        title: loc.silentReceive,
        reusableTab: loc.silentAddressTypeSilentPayment,
        taprootTab: loc.silentReceiveTabTaproot,
        reusableStatus: state.isAutoScanEnabled
            ? loc.silentScanAutoScanOn
            : loc.silentReceiveManualScanRequired,
        reusableInfo: loc.silentReceiveReusableInfo,
        reusableUnavailable: loc.silentReceiveReusableUnavailable,
        taprootHeadline: loc.silentReceiveTaprootHeadline,
        taprootInfo: loc.silentReceiveTaprootInfo,
        generate: loc.silentReceiveGenerateAddress,
        generateNew: loc.silentReceiveGenerateNewAddress,
        qrLabel: loc.receiveQRCode,
        shareLabel: loc.silentShare,
        copyLabel: loc.copyDialogButton,
        copiedMessage: loc.copiedToClipboard,
      ),
    );
  }
}
