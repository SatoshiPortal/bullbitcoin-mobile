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
  openTransactionDetails,
  openOrderDetails,
  askAboutOrder,
  openReceive,
  openBuy,
}

enum AtlasNavigationKind { push, replace, overlay, unavailable }

enum AtlasNavigationStatus { resolved, unresolved, ambiguous, notFramed }

typedef AtlasNavigationEdge = ({
  AtlasNavigationKind kind,
  AtlasNavigationStatus status,
  String? target,
});
