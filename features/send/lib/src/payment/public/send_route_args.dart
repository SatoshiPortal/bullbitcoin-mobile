import 'package:primitives/primitives.dart' show Outpoint;
import 'package:sync/sync.dart' show WalletKey;

import '../domain/incoming_payment_link.dart';

final class SendRouteArgs {
  final WalletKey? wallet;
  final bool isSpMode;
  final bool isSilentPaymentLink;
  final Set<Outpoint> selectedOutpoints;
  final bool isSweep;
  final IncomingRecipientClaim? Function()? claimRecipient;
  final void Function()? abandonRecipient;
  final bool Function()? admitEntry;
  final bool Function()? admitView;
  final bool Function()? admitMount;

  const SendRouteArgs({this.wallet, this.isSpMode = false})
    : isSilentPaymentLink = false,
      admitEntry = null,
      admitView = null,
      admitMount = null,
      claimRecipient = null,
      abandonRecipient = null,
      selectedOutpoints = const {},
      isSweep = false;

  const SendRouteArgs.incoming({
    this.isSpMode = false,
    this.isSilentPaymentLink = false,
    this.admitEntry,
    this.admitView,
    this.admitMount,
    required IncomingRecipientClaim? Function() this.claimRecipient,
    required void Function() this.abandonRecipient,
  }) : wallet = null,
       selectedOutpoints = const {},
       isSweep = false;

  const SendRouteArgs.sp()
    : wallet = null,
      admitEntry = null,
      admitView = null,
      admitMount = null,
      isSpMode = true,
      isSilentPaymentLink = false,
      selectedOutpoints = const {},
      isSweep = false,
      claimRecipient = null,
      abandonRecipient = null;

  SendRouteArgs.selected({
    required WalletKey this.wallet,
    required Set<Outpoint> outpoints,
  }) : isSpMode = false,
       admitEntry = null,
       admitView = null,
       admitMount = null,
       isSilentPaymentLink = false,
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
       admitEntry = null,
       admitView = null,
       admitMount = null,
       isSilentPaymentLink = false,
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
