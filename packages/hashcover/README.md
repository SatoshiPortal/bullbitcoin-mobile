# hashcover

Flutter binding to the hashcover P2MR (BIP 360) and `OP_CHECKSHRINCS` wallet library for Bull Bitcoin Mobile.

## Pinned library

- Repository: `https://github.com/SatoshiPortal/bdk-hashcover`
- `bdk_wallet` revision: `30a15c6995f0318682f0fbda78baf60ad2d5305c`
- `miniscript` patch revision: `6db34cb14f8b40e9a9603f52b5036f554a472d39`

## Key derivation and storage

- Master key derived from the BIP 39 recovery phrase and optional passphrase using test-network version bytes.
- ECC account: `m/360'/1'/0'` (`p2mr::wallet_descriptors` with receive `/0/*` and change `/1/*`).
- SHRINCS seed: `m/360'/1'/1'`, with `Structure::balanced(8)` (256 stateful signatures of constant size).
- No recovery phrase, seed, or private key is ever stored: the wallet persists only public descriptors (`wallet.dat`) and local stateful counter state (`state_dir`), and `sign_and_broadcast` re-derives keys on demand and drops them immediately after signing.
