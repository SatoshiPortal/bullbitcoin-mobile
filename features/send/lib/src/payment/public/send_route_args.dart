import 'package:primitives/primitives.dart' show Outpoint;
import 'package:sync/sync.dart' show WalletKey;

import '../domain/incoming_payment_link.dart';

final class SendRouteArgs {
  final WalletKey? wallet;
  final bool isSpMode;
  final Set<Outpoint> selectedOutpoints;
  final bool isSweep;
  final IncomingRecipientClaim? Function()? claimRecipient;
  final void Function()? abandonRecipient;

  const SendRouteArgs({this.wallet, this.isSpMode = false})
    : claimRecipient = null,
      abandonRecipient = null,
      selectedOutpoints = const {},
      isSweep = false;

  const SendRouteArgs.incoming({
    required IncomingRecipientClaim? Function() claimRecipient,
    required void Function() abandonRecipient,
  }) : this._incoming(claimRecipient, abandonRecipient);

  const SendRouteArgs._incoming(this.claimRecipient, this.abandonRecipient)
    : wallet = null,
      isSpMode = false,
      selectedOutpoints = const {},
      isSweep = false;

  const SendRouteArgs.sp()
    : wallet = null,
      isSpMode = true,
      selectedOutpoints = const {},
      isSweep = false,
      claimRecipient = null,
      abandonRecipient = null;

  SendRouteArgs.selected({
    required WalletKey this.wallet,
    required Set<Outpoint> outpoints,
  }) : isSpMode = false,
       selectedOutpoints = Set.unmodifiable(outpoints),
       isSweep = false,
       claimRecipient = null,
       abandonRecipient = null {
    _validate();
  }

  SendRouteArgs.sweep({
    required WalletKey this.wallet,
    required Set<Outpoint> outpoints,
  }) : isSpMode = false,
       selectedOutpoints = Set.unmodifiable(outpoints),
       isSweep = true,
       claimRecipient = null,
       abandonRecipient = null {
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
