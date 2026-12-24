/// App actions with a matching control in the atlas.
enum AtlasNavigationAction {
  openSend,
  openSilentSend,
  openSelectedSend,
  openSweep,
  openBroadcast,
  scanBroadcastQr,
  scanBroadcastNfc,
  readColdcardNfc,
  scanRecipientQr,
  consolidate,
  accelerate,
  finishSend,
  readImportColdcardNfc,
  finishImport,
  openSpSettings,
  openSpCoins,
  openSpScan,
  openSpHeaderValidation,
  openSpReceive,
  nameView,
  confirmViewDelete,
  openReceiveBitcoin,
  openReceiveLightning,
  openReceiveLiquid,
  continueReceiveLightning,
  openReceivePayjoinSettings,
  openTransactionDetails,
  openOrderDetails,
  openReceive,
  openBuy,
  askAboutOrder,
  openSwapRestore,
  openSwapRescue,
  openAutoSwapEditor,
  confirmSwap,
  writeSignerNfc,
  showSignerInstructions,
}

/// How the app moves to a route: [push] adds it, [replace] swaps the current
/// page for it in place, and [go] rebuilds the stack from its location.
enum AtlasNavigationKind { push, replace, overlay, unavailable, go }

enum AtlasNavigationStatus { resolved, unresolved, ambiguous, notFramed }

typedef AtlasNavigationEdge = ({
  AtlasNavigationKind kind,
  AtlasNavigationStatus status,
  String? target,
});
