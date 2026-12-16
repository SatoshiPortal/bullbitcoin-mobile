# Fees

`Fees` publishes typed Bitcoin and Liquid network-fee estimates. `Fees.open` receives the Sync wallet connection port for Electrum, the Mempool capability for endpoint selection and the host's preference callbacks. It owns no database or key material.

## Source routing

When no preference is saved, Bitcoin mainnet and testnet use Mempool only if Electrum allows a direct alternative and the active Mempool base is known and not an onion. A configured Electrum proxy, an active Electrum onion, or an unknown route keeps Electrum as the default. Settings → Wallet → Bitcoin fee source can override the default; an unrecognized saved value still resolves to Electrum. `estimate(network, {source})` uses an explicit source override, the saved preference, or the default, subject to the network routing below.

Only the selected Bitcoin source is queried. An unavailable Electrum estimate is not retried against Mempool, and an unavailable Mempool estimate is not retried against Electrum. The connection port may retry another Electrum server within the Electrum source; the direct Mempool datasource requests `/api/v1/fees/precise` and falls back to `/api/v1/fees/recommended` on the same server. Onion bases cannot use that transport, even when Mempool is selected explicitly.

Network routing takes precedence over both the explicit override and the saved preference:

- Liquid returns four tiers at the network minimum-relay rate without querying either Bitcoin source.
- Bitcoin regtest uses Electrum with confirmation targets 1, 3 and 6; other Bitcoin networks use 1, 6 and 24 when Electrum is selected.
- Bitcoin signet returns `Err(FeeEstimateUnavailableFailure())`.

## Values and conversions

`FeeOptions` carries `fastest`, `economic`, `slow` and `minRelay`; `FeeSelection` names those three presets and `custom`. A `NetworkFee` is either an `AbsoluteFee` in satoshis or a `RelativeFee` in BDK's native sat/kWU unit, where 1 sat/vB equals 250 sat/kWU. Both remote sources emit relative fees.

`NetworkFee.toAbsolute(vsize)` converts a rate for one transaction size, rounding half up. `FeeOptions.toAbsolute(vsize)` and `FeeOptions.toRelative(vsize)` convert a complete preset set and keep `minRelay` as a rate. `RelativeFeeDisplay` exposes sat/vB and sat/kvB values for display, not as a storage round trip.

## Floors

`NetworkFeeRelayPolicy` owns the shared minimum-relay and replacement-fee calculations used by commit gates and fee presentation. The static minimum is 0.1 sat/vB, or 25 sat/kWU; the incremental relay rate is 250 sat/kWU. Commit gates prefer a live `FeeOptions.minRelay` floor when one is available.

Mempool floors every tier at `max(minimumFee, 0.1)` sat/vB, so its `minimumFee` response supplies a live floor. Electrum supplies no equivalent live admission floor, so its mapping uses the static minimum. Both mappers cap rates at 1000 sat/vB and preserve Fastest ≥ Economic ≥ Slow.

## Failures

Fallible operations return `Result` with the sealed `FeesFailure` family: `FeeEstimateUnavailableFailure`, `FeeSourceReadFailure` and `FeeSourceWriteFailure`.

## Dependencies

- `sync` supplies `WalletConnectionPort` and Electrum chain operations; `mempool` resolves the active server base, while this package performs the fee HTTP requests through Dio.
- `primitives` supplies shared values and results; `bull_payjoin` defines the receiver fee-estimation port implemented by `Fees.payjoin`.
