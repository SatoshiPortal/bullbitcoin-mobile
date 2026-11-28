import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullInputText, BullThemeX, BullTypographyX, Gap;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scanning/scanning.dart';

import '../presentation/scan_anything_cubit.dart';
import '../presentation/scan_anything_failure_l10n.dart';
import '../presentation/scan_anything_l10n.dart';
import '../scan_action_handlers.dart';
import 'scan_result_view.dart';

/// The scanner and paste field; the result replaces them once identified.
class ScanAnythingScreen extends StatelessWidget {
  final ScanActionHandlers actions;

  const ScanAnythingScreen({super.key, required this.actions});

  @override
  Widget build(BuildContext context) {
    final hasContent = context.select(
      (ScanAnythingCubit cubit) => cubit.state is ScanIdentified,
    );
    return PopScope(
      canPop: !hasContent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.read<ScanAnythingCubit>().reset();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(context.scanLoc.scanTitle)),
        body: SafeArea(
          child: hasContent
              ? ScanResultView(actions: actions)
              : const _ScanInput(),
        ),
      ),
    );
  }
}

class _ScanInput extends StatelessWidget {
  const _ScanInput();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ScanAnythingCubit>();
    return Column(
      children: [
        Expanded(
          child: QrScannerWidget.isSupported
              ? QrScannerWidget(onScanned: cubit.onScanned)
              : const _CameraUnavailable(),
        ),
        const _PasteSheet(),
      ],
    );
  }
}

class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.no_photography_outlined,
              size: 48,
              color: context.bull.textMuted,
            ),
            const Gap(16),
            Text(
              context.scanLoc.scanCameraUnavailable,
              textAlign: TextAlign.center,
              style: context.bullType.body.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasteSheet extends StatelessWidget {
  const _PasteSheet();

  Future<void> _paste(ScanAnythingCubit cubit) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.trim().isEmpty) return;
    await cubit.paste(text);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ScanAnythingCubit>();
    final state = context.watch<ScanAnythingCubit>().state;
    final (input, isIdentifying) = switch (state) {
      ScanInput(:final input) => (input, false),
      ScanIdentifying(:final input) => (input, true),
      ScanIdentified() => ('', false),
    };
    final loc = context.scanLoc;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(loc.scanInstruction, style: context.bullType.body),
          const Gap(16),
          BullInputText(
            value: input,
            onChanged: cubit.updateInput,
            hint: loc.scanPasteHint,
            maxLines: 1,
            disabled: isIdentifying,
            enableSuggestions: false,
            autocorrect: false,
            rightIcon: Icon(Icons.paste_sharp, color: context.bull.onSecondary),
            rightActionLabel: loc.scanPaste,
            onRightTap: () => _paste(cubit),
            onDone: (_) => cubit.identifyInput(),
          ),
          const Gap(12),
          _Status(state: state),
          const Gap(12),
          BullButton.primary(
            label: loc.scanContinue,
            onPressed: input.trim().isEmpty || isIdentifying
                ? null
                : cubit.identifyInput,
          ),
          if (NfcBottomSheet.isSupported) ...[
            const Gap(8),
            BullButton.secondary(
              label: loc.scanReadNfc,
              iconData: Icons.nfc,
              iconFirst: true,
              onPressed: isIdentifying
                  ? null
                  : () => NfcBottomSheet.showReadNfc(
                      context: context,
                      title: loc.scanReadNfc,
                      onDataReceived: cubit.onScanned,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  final ScanAnythingState state;

  const _Status({required this.state});

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (state) {
      ScanInput(failure: final failure?) => (
        failure.toTranslated(context),
        context.bull.error,
      ),
      ScanInput(multipart: final progress?) => (
        context.scanLoc.scanMultipartProgress(
          progress.received,
          progress.total,
        ),
        context.bull.textMuted,
      ),
      _ => (null, null),
    };
    return SizedBox(
      height: 40,
      child: text == null
          ? null
          : Text(
              text,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.caption.copyWith(color: color),
            ),
    );
  }
}
