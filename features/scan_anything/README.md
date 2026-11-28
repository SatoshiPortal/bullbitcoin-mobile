# Scan Anything

One scanner for any QR code, NFC tag or pasted text. It says what the text is and offers what the user can do with it: pay it, swap to it, open it on the explorer, review and broadcast it, import it as watch-only, add it as an Electrum server, open the wallet that already holds it, or copy it. Recovery phrases and private keys are recognized only to warn: they are never shown, kept or offered for import. Content for another network than the app's shows a message and no actions.

The host mounts it once and adds the route; Quick Actions opens it.

```dart
final scanAnything = ScanAnythingFeature.mount(
  inventory: () => inventory,
  environment: () => preferences,
  silent: () => silent,
  links: () => mempool.links,
  canSwapTo: swapFeature.canTransferTo,
  actions: ScanActionHandlers(/* the screens each action opens */),
);

await ScanAnythingNavigation.open(context);
```

## Dependencies

Each format is read by the member that owns it; the scanner only refuses secrets and recognizes txids and raw transactions itself.

- `address_view` parses and checks payment requests on any network (`PaymentDestinations.detectOnAnyNetwork`).
- `silent` checks silent payment addresses with BWK and says whether its wallet can pay one.
- `wallet_import` parses extended keys, descriptors and signer JSON exports (`WatchOnlyInput`, `WatchOnlyExport`).
- `electrum` parses Electrum server addresses, as the server settings do.
- `secrets` finds the wallet that holds a scanned key without handing out descriptors (`WalletInventory.findWalletByPublicKey`).
- `scanning` supplies the camera and NFC readers; `mempool` builds explorer links on the user's server.

The screens actions open belong to Send, Swap, Network and Wallet Import. The host passes them in `ScanActionHandlers`, along with Swap's `canTransferTo`, so the scanner depends on none of those features and none of them has to avoid depending on it.
