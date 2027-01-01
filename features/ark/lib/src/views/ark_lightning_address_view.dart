import 'dart:async';

import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart' show Image, StreamBuilder;
import 'package:receive_pages/receive_pages.dart';

import '../domain/ark_lightning_address.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_lightning_address_cubit.dart';

/// The handle is typed in lowercase, as the server takes no other. A refusal shows until the handle is edited.
class ArkLightningAddressView extends StatefulWidget {
  final ArkLightningAddressCubit cubit;
  const ArkLightningAddressView({super.key, required this.cubit});

  @override
  State<ArkLightningAddressView> createState() =>
      _ArkLightningAddressViewState();
}

class _ArkLightningAddressViewState extends State<ArkLightningAddressView> {
  String _handle = '';
  String? _submitted;

  @override
  Widget build(BuildContext context) => StreamBuilder<ArkLightningAddressState>(
    stream: widget.cubit.stream,
    builder: (context, _) {
      final state = widget.cubit.state;
      final loc = arkLocalizationsOf(context);
      final address = state.address;
      final refusal = _handle == _submitted ? state.refusal : null;
      return ArkLightningAddressPage(
        onBack: () => Navigator.pop(context),
        onHandle: (value) => setState(() => _handle = value.toLowerCase()),
        onSetUp:
            !state.loaded ||
                state.saving ||
                !ArkLightningHandle.isValid(_handle)
            ? null
            : () {
                setState(() => _submitted = _handle);
                unawaited(widget.cubit.register(_handle));
              },
        qrLogo: Image(
          image: BullBrandAssets.mark,
          color: context.bull.onSurfaceFixed,
        ),
        onCopy: () {
          if (address == null) return;
          Clipboard.setData(ClipboardData(text: address));
          showReceiveCopiedMessage(context);
        },
        data: ArkLightningAddressPageData(
          loading: !state.loaded && state.failure == null,
          saving: state.saving,
          failure: state.failure?.toTranslated(context),
          address: address,
          form: state.loaded && address == null,
          domain: widget.cubit.domain,
          handle: _handle,
          error: switch (refusal?.reason) {
            null => null,
            ArkLightningAddressRefusal.taken => loc.arkLightningAddressTaken,
            ArkLightningAddressRefusal.reserved =>
              loc.arkLightningAddressReserved,
            ArkLightningAddressRefusal.clock => loc.arkLightningAddressClock,
            ArkLightningAddressRefusal.other => refusal?.message,
          },
        ),
      );
    },
  );
}
