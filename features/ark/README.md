# Ark feature

## Exit notifications

The Android Regtest Ark worker may notify when a fresh, complete exit observation shows every member of a journalled exit group as claimable. A separate durable ledger keeps one platform ID per account and group; it never replays a show from a stored observation. Claim admission records and attempts cancellation while the Ark writer is held, and a later observation retries an interrupted cancellation. A fresh observation that no longer shows the whole group claimable withdraws its alert without announcing the group again. A refused OS permission settles the alert without a backlog; an undetermined or unavailable gateway can retry only after another fresh observation.

The foreground creates the ledger and the headless worker opens only an existing ledger. A missing initialized ledger, a damaged marker or invalid stored state is refused rather than silently resetting deduplication. SQLite and Android effects are not atomic: a crash after claim admission can leave an alert visible until a later observation, and a crash after showing can replay the same ID without an intervening cancellation. A notification the user has dismissed can still be shown again after an interruption. These alerts do not prove that a claim has been signed, broadcast or confirmed.

## Expiry payouts

After each foreground pass, `SweepArkExpiryPayoutsUsecase` moves what the server paid for expired VTXOs from the Ark reserve to a fresh address of the Secure Bitcoin wallet the account belongs to. The address is labelled before anything is sent to it and the transaction after, both through `ArkAppServices.labelExpiryPayout`. Without that service, or when the label cannot be stored, nothing is sent and the payout stays in the reserve. The headless worker never sweeps.

## Autoswap

Before each foreground renewal, `RunArkAutoswapUsecase` sends a large Ark balance to Bitcoin: from 500,000 sats it sends the excess over 250,000, as far as it consists of VTXOs less than 1,008 blocks from expiry, for a total fee of at most 3%. The user can change the amounts, the fee limit and the receiving wallet, which is the Secure Bitcoin wallet by default. The choice is separate from the Liquid autoswap's. It is on for every account until the user turns it off in Ark settings; the notice shown when Ark is turned on states the amounts.

Autoswap comes first so that nothing is renewed, at a cost, just before it leaves Ark; renewal leaves out the VTXOs of a pending payment. Whatever stops a transfer, a fee above the limit included, leaves the VTXOs to the renewal that follows. There is one transfer at a time: its operation is stored before it is submitted, and an unclear outcome is never followed by a second attempt. The receiving address is labelled before anything is sent to it and kept until it is used. The headless worker never sends.

## Checking the server

The server runs the scheduled renewals while the app is closed, so the app checks two things afterwards.

**That it ran them.** The wallet library keeps a scheduled renewal in place once its height has come and leaves its VTXOs out of what it renews by itself, so a renewal the server missed would run to expiry. Once the server is later than the wallet's grace, the next foreground or background pass asks for those VTXOs explicitly, which replaces the missed renewal. Until that is accepted the Ark screen and the VTXO details warn.

**That the co-signers signed.** Each renewed VTXO comes with a proof of which co-signers signed it. A foreground pass fetches the proof and the library verifies it against the public keys built into the app. This happens after the renewal, so it warns and refuses nothing: the server is what waits for the co-signers. A proof that was never delivered warns like one that is wrong. Boarded and received VTXOs have no renewal to verify. The check is off when the build names no keys.

## Dependencies

- `sync` supplies funding, wallet display data and the native runtime used by Ark journeys.
- `address_view` renders the admitted funding address, and `spend` prepares, signs and broadcasts reserve top-ups from the account's bound wallet.
