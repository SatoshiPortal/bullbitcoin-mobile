import 'package:primitives/primitives.dart' show Outpoint;
import 'package:sync/sync.dart' show WalletKey;

final class SendRouteArgs {
  final WalletKey? wallet;
  final bool isSpMode;
  final Set<Outpoint> selectedOutpoints;
  final bool isSweep;

  /// A payment request handed over by the caller, applied as if scanned.
  final String? paymentRequest;

  const SendRouteArgs({this.wallet, this.isSpMode = false})
    : selectedOutpoints = const {},
      isSweep = false,
      paymentRequest = null;

  const SendRouteArgs.sp()
    : wallet = null,
      isSpMode = true,
      selectedOutpoints = const {},
      isSweep = false,
      paymentRequest = null;

  const SendRouteArgs.request(
    String this.paymentRequest, {
    this.isSpMode = false,
  }) : wallet = null,
       selectedOutpoints = const {},
       isSweep = false;

  SendRouteArgs.selected({
    required WalletKey this.wallet,
    required Set<Outpoint> outpoints,
  }) : isSpMode = false,
       selectedOutpoints = Set.unmodifiable(outpoints),
       isSweep = false,
       paymentRequest = null {
    _validate();
  }

  SendRouteArgs.sweep({
    required WalletKey this.wallet,
    required Set<Outpoint> outpoints,
  }) : isSpMode = false,
       selectedOutpoints = Set.unmodifiable(outpoints),
       isSweep = true,
       paymentRequest = null {
    _validate();
  }

  void _validate() {
    if (selectedOutpoints.isEmpty) {
      throw ArgumentError.value(
        selectedOutpoints,
        'outpoints',
        'must not be empty',
      );
    }
  }
}
