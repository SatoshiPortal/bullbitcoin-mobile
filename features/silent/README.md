# Silent Payments

`package:silent/silent.dart` exposes the account capability, owned values and failures, and typed wallet and settings navigation. The host mounts the feature once through `package:silent/setup.dart`, supplies the exact-network default Bitcoin fingerprint and existing navigation and presentation callbacks, and installs the delegate from `package:silent/localizations.dart`.

The member owns the BWK account and its sessions, foreground scan and listener recovery, and the setup, wallet and settings screens. It resolves opaque secret handles through `Secrets` and uses the existing dedicated keychain capability; the extraction does not migrate account files or keychain entries.

`SilentAvailability` owns the non-secret Experimental opt-in/opt-out in async shared preferences. An absent key defaults to off unless an unrevoked Silent Payments wallet or account data already exists, with no startup write or migration. Superuser, Experimental, and the active Bitcoin network still gate access. Turning the feature off revokes the wallet before persisting the preference.

On regtest, a build with `BULL_REGTEST_HOST` uses the fixture Blindbit endpoint (HTTP port 8000) and the shared profile's Bitcoin Electrum endpoint (TCP port 50000 unless overridden). Without a local host, the shared regtest profile does not provide Blindbit, so Silent Payments keeps discovering both defaults at runtime.
