# Third-Party Notices

The optional mobile Snowflake transport uses the precompiled IPtProxy 5.10.0 distribution. The Rust Arti client remains built from the Cargo lockfile; Go is not part of this repository's build toolchain.

## IPtProxy 5.10.0

- Project: <https://github.com/tladesignz/IPtProxy>
- Source tag: `5.10.0`
- Source commit: `9f533ed6a3946487941e4a4a97fbc3ff8087966b`
- Android coordinate: `com.netzarchitekten:IPtProxy:5.10.0`
- Android AAR SHA-256: `b93f7af359b0d6cf01ecd469cc3db52562ee147afbb3a4e93ad15ee122126631`
- iOS xcframework zip SHA-256: `b7a09fa7244f279b137fa4cdb654d01b9a7c11c5d52dba9a11ce2015aa3b1c92`
- iOS device binary SHA-256: `6d0b640257469ca3eb1bb0de3818561ca9247d4bb5ef843351074a5c9cd65f7b`
- iOS simulator binary SHA-256: `6bef7484d61c81f659538a6f3f63f8d9157d8a45d9de6c760495b0e886827f69`
- IPtProxy wrapper license: MIT

The tag and source commit are not cryptographically signed. Android and iOS builds independently verify the downloaded binary against the reviewed SHA-256 value and fail on a mismatch.

The upstream binary is not reproducible from source as published: its build scripts use moving Go tooling and its embedded build information contains local paths. This package therefore pins and verifies the reviewed precompiled artifacts rather than claiming source-level reproducibility.

## Bundled Components

IPtProxy embeds multiple transports rather than only Snowflake. IPtProxy 5.10.0 (`IPtProxy.go/go.mod`, Go 1.26.10) bundles `snowflake/v2 v2.15.4`, `lyrebird v0.0.0-20261201155143-0332f937b740`, `dnstt v1.20260501.0`, and `webtunnel v0.0.7`. Consult the release's complete dependency set and corresponding license texts before distribution.

- Snowflake: BSD-3-Clause
- Lyrebird: GPL-3.0
- DNSTT and transitive Go modules: see the IPtProxy 5.10.0 source tree and module lock

Because the distributed binary includes GPL-3.0 code even though this package invokes only Snowflake, production distribution requires legal approval and compliance with all applicable source-offer and notice obligations.
