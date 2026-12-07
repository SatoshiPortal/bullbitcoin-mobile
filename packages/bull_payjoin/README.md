# Payjoin

Mainnet, testnet and regtest share one admitted, encrypted `databases/payjoin.sqlite`. Session, reservation and delayed-operation identity includes the canonical Bitcoin network, so identical provider ids cannot cross network boundaries. Published standalone legacy files are opened read-only and projected from their historical schemas. Current sessions, policy flags, prior migration evidence and input reservation information are preserved; development-only regtest stores are not compatibility sources.

The pending schema-3 snapshot is amended before its first release. A development install that already created an intermediate schema-3 snapshot has no supported in-place upgrade: export any required backup first, then clear app data with `adb shell pm clear <applicationId>` or reinstall the app before opening this revision.

The earlier root-import marker is not enough to certify all historical rows: it was computed after filtering. The encrypted cutover verifies its coverage and current identities before activation and does not quarantine or recreate unreadable files. No source files are retired by this owner.
