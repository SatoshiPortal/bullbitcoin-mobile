import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_cubit.dart';

class SpReceiveScreen extends StatelessWidget {
  const SpReceiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<SpCubit>();
    final state = cubit.state;
    final loc = context.silentLoc;
    return SpReceivePage(
      reusableAddress: state.spAddress,
      taprootAddress: state.taprootReceiveAddress,
      isLoading: state.isLoading,
      onGenerate: state.isGeneratingAddress
          ? null
          : cubit.generateTaprootAddress,
      copy: (
        title: loc.silentReceive,
        reusableTab: loc.silentAddressTypeSilentPayment,
        taprootTab: loc.silentReceiveTabTaproot,
        reusableStatus: state.isAutoScanEnabled
            ? loc.silentScanAutoScanOn
            : loc.silentReceiveManualScanRequired,
        reusableInfo: loc.silentReceiveReusableInfo,
        reusableUnavailable: loc.silentReceiveReusableUnavailable,
        taprootInfo: loc.silentReceiveTaprootInfo,
        taprootEmpty: loc.silentReceiveTaprootEmpty,
        generate: loc.silentReceiveGenerateAddress,
        generateNew: loc.silentReceiveGenerateNewAddress,
        qrLabel: loc.receiveQRCode,
        addressTitle: loc.silentAddressLabel,
        viewLabel: loc.receiveViewAddress,
        copyLabel: loc.copyDialogButton,
        copiedMessage: loc.copiedToClipboard,
      ),
    );
  }
}
